"""A web application that signs people in with OpenID Connect and hears of sign-outs, and a browser to visit it.

Just enough of both for the lifecycle tests. The `openid` suite in tests/interop has a real one.
"""
import base64
import hashlib
import http.client
import http.server
import json
import pathlib
import re
import ssl
import subprocess
import threading
import time
import urllib.parse


def part(token, n):
    """One part of a signed token. What it says is not checked here: the interop suite does that."""
    p = token.split(".")[n]
    return json.loads(base64.urlsafe_b64decode(p + "=" * (-len(p) % 4)))


class WebApp:
    """Listens on this computer, with a certificate from an authority of its own."""

    def __init__(self, lab, port, name="wiki"):
        self.lab, self.port, self.name, self.heard, self.told, self.answer, self.server = lab, port, name, [], [], 200, None
        self.dir = pathlib.Path(lab.dir) / f"app-{name}"
        self.dir.mkdir()
        key, cert = self.dir / "key.pem", self.dir / "cert.pem"
        conf = self.dir / "conf"
        conf.write_text("[req]\ndistinguished_name=n\n[n]\n[v]\nbasicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:localhost\n")
        subprocess.run(["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-nodes", "-keyout", key, "-out", cert, "-days", "5", "-subj", "/CN=localhost", "-config", conf, "-extensions", "v"], check=True, capture_output=True)
        self.cert, self.key = cert, key

    def add_to(self, server):
        """Register it. Returns what the program said."""
        said = server.do("app", "add", self.name, f"https://localhost:{self.port}/cb", "--sign-out", f"https://localhost:{self.port}/out")
        self.secret = re.search(r"not shown again: (\S+)", said).group(1)
        (server.home / "tls/applications.pem").write_bytes(self.cert.read_bytes())
        return said

    def open(self):
        app = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_POST(self):
                form = urllib.parse.parse_qs(self.rfile.read(int(self.headers["Content-Length"])).decode())
                if app.answer == 200:
                    said = part(form["logout_token"][0], 1)
                    app.told.append((said["sid"], said["iss"]))
                    app.heard.append(said["sid"])
                self.send_response(app.answer)
                self.send_header("Content-Length", "0")
                self.end_headers()

            def log_message(self, *_):
                pass

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", self.port), Handler)
        c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        c.load_cert_chain(self.cert, self.key)
        self.server.socket = c.wrap_socket(self.server.socket, server_side=True)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def close(self):
        if self.server:
            self.server.shutdown()
            self.server.server_close()
            self.server = None


class Browser:
    """What a browser and the page in it do, without the page."""

    def __init__(self, server, shared=""):
        """`shared` is the address that the applications share. `server` is where its name leads, which can change."""
        self.shared, self.server, self.cookie, self.problem, self.issuer = shared, server, "", "", ""

    @property
    def place(self):
        """The host and port of the address that this browser is at."""
        return self.shared.removeprefix("https://") or f"{self.server.name}.corp.example.test:{self.server.port(10443)}"

    def send(self, method, path, body, headers):
        c = ssl.create_default_context(cafile=str(self.server.home / "tls/ca.pem"))
        port = self.server.port(10443)
        h = http.client.HTTPSConnection("127.0.0.1", port, timeout=20)
        h.sock = c.wrap_socket(__import__("socket").create_connection(("127.0.0.1", port), 20), server_hostname=self.place.split(":")[0])
        h.request(method, path, body, {"Host": self.place, **headers})
        r = h.getresponse()
        text = r.read().decode()
        if (new := r.getheader("Set-Cookie")) is not None:
            self.cookie = new.split(";")[0].split("=", 1)[1]
        h.close()
        said = json.loads(text or "{}")
        self.problem = said.get("problem", "")
        return r.status, said

    def ask(self, what, **body):
        return self.send("POST", f"/account/{what}", json.dumps(body), {"Origin": f"https://{self.place}", "Content-Type": "application/json", "Cookie": f"__Host-bloodwood={self.cookie}"})

    def sign_in(self, name, password):
        return self.ask("password", name=name, password=password)[0] == 200

    def visit(self, app):
        """Go to the application with the sign-in from here. Returns the name of the session that it gets."""
        proof = "a-verifier-that-is-long-enough-for-the-standard"
        back = f"https://localhost:{app.port}/cb"
        q = urllib.parse.urlencode({"client_id": app.name, "redirect_uri": back, "response_type": "code", "scope": "openid", "code_challenge_method": "S256", "code_challenge": base64.urlsafe_b64encode(hashlib.sha256(proof.encode()).digest()).rstrip(b"=").decode()})
        status, page = self.ask("app", query=q, since="")
        status, r = self.ask("enter", query=q, since=page.get("since", ""))
        if status != 200:
            return None
        code = urllib.parse.parse_qs(urllib.parse.urlparse(r["go"]).query)["code"][0]
        basic = base64.b64encode(f"{app.name}:{app.secret}".encode()).decode()
        status, t = self.send("POST", "/openid/token", urllib.parse.urlencode({"grant_type": "authorization_code", "code": code, "redirect_uri": back, "code_verifier": proof}), {"Content-Type": "application/x-www-form-urlencoded", "Authorization": f"Basic {basic}"})
        if status != 200:
            return None
        self.issuer = part(t["id_token"], 1)["iss"]
        return part(t["id_token"], 1).get("sid", "")

    def sign_out(self):
        return self.ask("bye", query="", sure=True)[0] == 200
