"""What the lifecycle tests share: servers that are started and stopped, clients, and a picture of a domain.

Loopback and high ports only. Every server that a test starts is stopped by it, by its own process id.
"""
import base64
import os
import pathlib
import re
import shutil
import signal
import struct
import subprocess
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
NEW = ROOT / "build" / "bloodwood"
OLD = pathlib.Path(os.environ.get("OLD_VERSION", ROOT / "build" / "old"))
BASE = "DC=corp,DC=example,DC=test"
CONFIG = f"CN=Configuration,{BASE}"
ADMIN_PW = "Red-Gum-Sap-2027"


def tool(name, *places):
    for p in places:
        if (pathlib.Path(p) / name).exists():
            return str(pathlib.Path(p) / name)
    return shutil.which(name) or name


LDAP = lambda name: tool(name, "/opt/homebrew/opt/openldap/bin")
KRB = lambda name: tool(name, "/opt/homebrew/opt/krb5/bin")


class Failed(Exception):
    pass


class Lab:
    """One domain with its servers, in a folder of its own."""

    def __init__(self, name, offset):
        self.name, self.offset = name, offset
        # macOS allows a socket path of 104 characters.
        self.dir = pathlib.Path(tempfile.mkdtemp(prefix="bwl.", dir="/tmp"))
        self.servers, self.lines, self.bad = {}, [], 0

    def check(self, what, good, why=""):
        self.lines.append(f"{'ok   ' if good else 'FAIL '} {self.name}: {what}")
        if not good:
            self.bad += 1
            self.lines += ["      " + x for x in str(why).strip().splitlines()[-12:]]
        return good

    def must(self, what, good, why=""):
        if not self.check(what, good, why):
            raise Failed(what)

    def close(self):
        for s in self.servers.values():
            s.kill()
        for m in getattr(self, "mounts", []):
            m()
        shutil.rmtree(self.dir, ignore_errors=True)


def soon(what, seconds=30, every=0.25):
    """Wait until something is so."""
    end = time.time() + seconds
    while True:
        if what():
            return True
        if time.time() > end:
            return False
        time.sleep(every)


class Server:
    def __init__(self, lab, name, offset, home=None, program=NEW):
        self.lab, self.name, self.offset, self.program = lab, name, offset, pathlib.Path(program)
        self.home = pathlib.Path(home or lab.dir / name)
        self.process = None
        lab.servers[name] = self

    def port(self, base):
        return base + self.offset

    def run(self, *args, given="", program=None, home=None, limit=60):
        """A command of the program. Returns whether it worked, and what it said."""
        p = pathlib.Path(program or self.program)
        share = (OLD if p.is_relative_to(OLD) else ROOT) / "share" / "schema"
        r = subprocess.run([str(p), *map(str, args), "--home", str(home or self.home)], input=given + "\n", capture_output=True, text=True, timeout=limit, env=dict(os.environ, BLOODWOOD_SCHEMA=str(share)))
        return r.returncode == 0, r.stdout + r.stderr

    def do(self, *args, given=""):
        good, said = self.run(*args, given=given)
        if not good:
            raise Failed(f"{self.name}: bloodwood {' '.join(map(str, args))}: {said}")
        return said

    def kerberos(self):
        return re.search(r"(?m)^kerberos_port = (\d+)", (self.home / "bloodwood.conf").read_text()).group(1)

    def settle(self, **settings):
        f = self.home / "bloodwood.conf"
        text = f.read_text()
        for k, v in settings.items():
            text, n = re.subn(rf"(?m)^{k} = .*$", f"{k} = {v}", text)
            if not n:
                text += f"{k} = {v}\n"
        f.write_text(text)

    def init(self):
        good, said = self.run("init", "--domain", "corp.example.test", "--netbios", "CORP", "--host", self.name, "--port-offset", self.offset, given=ADMIN_PW)
        if not good:
            raise Failed(said)
        self.settle(replicate_seconds=1, web_services="false")

    def join(self, first, password=ADMIN_PW):
        good, said = self.run("join", "--server", f"{first.name}.corp.example.test", "--address", f"127.0.0.1:{first.port(10636)}", "--ca", first.home / "tls/ca.pem", "--host", self.name, "--port-offset", self.offset, given=password)
        if good:
            self.settle(replicate_seconds=1, web_services="false")
        return good, said

    def start(self, wait=True, **how):
        self.log = open(self.home / "server.log", "a")
        self.log_from = self.log.tell()
        self.process = subprocess.Popen([str(self.program), "serve", "--home", str(self.home)], stdin=subprocess.DEVNULL, stdout=self.log, stderr=self.log, **how)
        if not wait:
            return True
        socket = self.home / "ldapi"
        # The socket can be left over from a server that was killed, so ask.
        ready = lambda: self.process.poll() is not None or (socket.exists() and self.run("roles")[0])
        soon(ready, 30, 0.1)
        return self.process.poll() is None

    def said(self, since_start=True):
        text = (self.home / "server.log").read_text(errors="replace")
        return text[self.log_from:] if since_start else text

    def stop(self):
        """Ask it to stop, as Ctrl-C does."""
        if self.process and self.process.poll() is None:
            self.process.send_signal(signal.SIGTERM)
            try:
                self.process.wait(20)
            except subprocess.TimeoutExpired:
                raise Failed(f"{self.name} did not stop")

    def kill(self):
        if self.process and self.process.poll() is None:
            self.process.kill()
            self.process.wait()

    # Clients.

    def ldap(self, program, *args, given=None, who=None, password=None):
        """An OpenLDAP tool on the local socket as the administrator, or over TLS as somebody."""
        env = dict(os.environ, LDAPTLS_CACERT=str(self.home / "tls/ca.pem"), LDAPTLS_REQCERT="allow")
        if who:
            how = ["-x", "-H", f"ldaps://127.0.0.1:{self.port(10636)}", "-D", who, "-w", password]
        else:
            how = ["-Q", "-Y", "EXTERNAL", "-H", "ldapi://" + str(self.home / "ldapi").replace("/", "%2F")]
        r = subprocess.run([LDAP(program), *how, *args], input=given, capture_output=True, text=True, timeout=60, env=env)
        return r.returncode, r.stdout + r.stderr

    def krb5(self):
        f = self.lab.dir / f"{self.name}.krb5"
        f.write_text(f"[libdefaults]\n default_realm = CORP.EXAMPLE.TEST\n dns_lookup_kdc = false\n dns_canonicalize_hostname = false\n rdns = false\n[realms]\n CORP.EXAMPLE.TEST = {{\n  kdc = 127.0.0.1:{self.kerberos()}\n  kpasswd_server = 127.0.0.1:{self.port(10464)}\n }}\n")
        return dict(os.environ, KRB5_CONFIG=str(f))

    def kinit(self, who, password=None, cache="cc", keytab=None):
        """Whether somebody can sign in with Kerberos."""
        a = [KRB("kinit"), "-c", f"FILE:{self.lab.dir}/{cache}"] + (["-k", "-t", str(keytab)] if keytab else []) + [who]
        return subprocess.run(a, input=(password or "") + "\n", capture_output=True, text=True, timeout=30, env=self.krb5()).returncode == 0

    def kvno(self, service, cache="cc", keytab=None):
        """Whether a ticket for a service is to be had, and fits its key file."""
        return subprocess.run([KRB("kvno"), *(["-k", str(keytab)] if keytab else []), "-c", f"FILE:{self.lab.dir}/{cache}", service], capture_output=True, text=True, timeout=30, env=self.krb5()).returncode == 0

    def reset(self, who, password, dn, new):
        """Set somebody's password over LDAP, as a service desk does. Returns the LDAP result."""
        value = base64.b64encode(f'"{new}"'.encode("utf-16-le")).decode()
        return self.ldap("ldapmodify", given=f"dn: {dn}\nchangetype: modify\nreplace: unicodePwd\nunicodePwd:: {value}\n", who=who, password=password)[0]

    # A picture of everything.

    def picture(self):
        """Every object with every value, by GUID: deleted ones and access rights too."""
        out = {}
        for base in (BASE, CONFIG, f"CN=Schema,{CONFIG}"):
            code, text = self.ldap("ldapsearch", "-LLL", "-o", "ldif-wrap=no", "-b", base, "-s", "sub", "-E", "pr=500/noprompt", "-E", "!1.2.840.113556.1.4.417", "(objectClass=*)", "*", "+", "nTSecurityDescriptor", "replPropertyMetaData", "msDS-ReplValueMetaData")
            if code:
                raise Failed(f"cannot read {base}: {text[-300:]}")
            for entry in text.split("\n\n"):
                o = {}
                for line in entry.splitlines():
                    if line and not line.startswith("#"):
                        k, _, v = line.partition(":")
                        o.setdefault(k.lower(), []).append(v.strip())
                if "objectguid" in o:
                    out[o["objectguid"][0]] = {k: sorted(v) for k, v in o.items()}
        return out


# What differs from one look to the next without anybody changing something.
PASSING = {"lastlogon", "logoncount", "badpwdcount", "badpasswordtime", "msds-replvaluemetadata", "lastlogontimestamp"}


def differences(a, b, but=()):
    """What is not the same in two pictures, in words."""
    out = []
    for g in a.keys() | b.keys():
        x, y = a.get(g), b.get(g)
        if not x or not y:
            out.append(f"{'gone' if x else 'new'}: {(x or y)['dn'][0]}")
            continue
        for k in x.keys() | y.keys():
            if k not in PASSING and k not in but and x.get(k) != y.get(k):
                out.append(f"{x['dn'][0]}: {k}: {str(x.get(k))[:90]} -> {str(y.get(k))[:90]}")
    return out


def may_reset(sd, sid):
    """An access list (MS-DTYP section 2.4.6) with one entry more: `sid` may reset passwords of users below."""
    raw = base64.b64decode(sd)
    at = struct.unpack_from("<I", raw, 16)[0]
    rev, _, size, count, z = struct.unpack_from("<BBHHH", raw, at)
    right = bytes.fromhex("7095 2900 6d24 d011 a768 00aa 006e 0529".replace(" ", ""))
    user = bytes.fromhex("ba7a 96bf e60d d011 a285 00aa 0030 49e2".replace(" ", ""))
    body = struct.pack("<II", 0x100, 3) + right + user + sid
    # For everything below, and only for that: container inherit, inherit only.
    ace = struct.pack("<BBH", 5, 0x0A, 4 + len(body)) + body
    acl = struct.pack("<BBHHH", 4, 0, size + len(ace), count + 1, z) + raw[at + 8:at + size] + ace
    # Only the list goes back.
    return base64.b64encode(struct.pack("<BBHIIII", 1, 0, 0x8004, 0, 0, 0, 20) + acl).decode()


def sid_bytes(text):
    p = [int(x) for x in text.split("-")[2:]]
    return struct.pack("<BB", 1, len(p) - 1) + p[0].to_bytes(6, "big") + b"".join(struct.pack("<I", x) for x in p[1:])
