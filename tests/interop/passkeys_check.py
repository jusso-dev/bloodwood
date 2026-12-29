"""Use the account site as a person does, in a browser steered over WebDriver.

Usage: passkeys_check.py BROWSER DRIVER_URL SITE USER PASSWORD
"""
import base64
import json
import sys
import time
import urllib.error
import urllib.request

browser, driver, site, user, password = sys.argv[1:6]
fails = 0


def call(method, path, body=None):
    data = None if body is None else json.dumps(body).encode()
    r = urllib.request.Request(driver + path, data=data, method=method, headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(r, timeout=60) as f:
            return json.load(f)["value"]
    except urllib.error.HTTPError as e:
        v = json.load(e)["value"]
        raise RuntimeError(f"{path}: {v.get('error')}: {v.get('message', '')[:300]}") from None


# Firefox uses a virtual authenticator only when it is told to, and then no real ones.
prefs = {"security.webauth.webauthn_enable_softtoken": True, "security.webauth.webauthn_enable_usbtoken": False}
options = {
    "Chromium": {"goog:chromeOptions": {"binary": "/usr/bin/chromium", "args": ["--headless=new", "--no-sandbox", "--disable-gpu", "--window-size=900,1000"]}},
    "Firefox": {"moz:firefoxOptions": {"binary": "/usr/bin/firefox-esr", "args": ["-headless", "--width=900", "--height=1000"], "prefs": prefs}},
}[browser]
session = "/session/" + call("POST", "/session", {"capabilities": {"alwaysMatch": options}})["sessionId"]


def js(code, *args):
    return call("POST", session + "/execute/sync", {"script": code, "args": list(args)})


def element(css):
    return list(call("POST", session + "/element", {"using": "css selector", "value": css}).values())[0]


def click(css):
    call("POST", f"{session}/element/{element(css)}/click", {})


def write(css, text):
    e = element(css)
    call("POST", f"{session}/element/{e}/clear", {})
    call("POST", f"{session}/element/{e}/value", {"text": text})


def shown(css):
    return js("const e = document.querySelector(arguments[0]); return !!e && e.offsetParent !== null;", css)


def text(css):
    return js("const e = document.querySelector(arguments[0]); return e && e.offsetParent !== null ? e.innerText : '';", css)


def until(what, seconds=20):
    end = time.time() + seconds
    while time.time() < end:
        if what():
            return True
        time.sleep(0.1)
    return False


def check(name, good):
    global fails
    print(f"{'ok   ' if good else 'FAIL '} {browser}: {name}", flush=True)
    if not good:
        fails += 1
        print("      problem:", text("#problem"), "| news:", text("#news"), "| page:", (js("return document.body.innerText") or "")[:500].replace("\n", " / "))


def shot(name):
    open(f"/tmp/shots/{browser.lower()}-{name}.png", "wb").write(base64.b64decode(call("GET", session + "/screenshot")))


def device(verified=True, kind="internal"):
    return call("POST", session + "/webauthn/authenticator", {"protocol": "ctap2", "transport": kind, "hasResidentKey": True, "hasUserVerification": True, "isUserConsenting": True, "isUserVerified": verified})


def keys(d):
    return call("GET", f"{session}/webauthn/authenticator/{d}/credentials")


def go(path="/account"):
    call("POST", session + "/url", {"url": site + path})
    until(lambda: js("const m = document.querySelector('main'); return !!m && m.ariaBusy === 'false';"))


def idle():
    """Wait until the page is done. Firefox goes on waiting when nothing on the device fits, as it would for a
    person who then presses Cancel."""
    done = lambda: js("return document.querySelector('main').ariaBusy === 'false';")
    if not until(done, 4) and shown("#cancel"):
        click("#cancel")
    return until(done)


def by_password(word=password):
    write("#name", user)
    write("#word", word)
    click("#password button")
    idle()


try:
    d = device()
    go()
    check("the page opens over TLS that the browser checked, and asks for a sign-in", shown("#use") and shown("#password") and js("return isSecureContext;"))
    shot("sign-in")
    click("#use")
    idle()
    check("without a passkey nothing happens, and the page says so", text("#problem").startswith("Nothing was done") and shown("#outside"))
    by_password("wrong")
    check("a wrong password is refused", text("#problem") .startswith("The name or the password is wrong") and js("return document.querySelector('#word').value") == "")
    by_password()
    check("the password signs in", shown("#inside") and user in text("#account") and shown("#none"))
    check("the script cannot read the cookie", js("return document.cookie") == "")

    write("#label", "Work <b>laptop</b>")
    click("#add button")
    idle()
    check("a passkey is added", text("#news").startswith("Added") and text("li strong") == "Work <b>laptop</b>" and len(keys(d)) == 1)
    made = keys(d)[0]
    check("it is bound to the domain and the authenticator holds the name", made["rpId"] == "corp.example.test" and made["isResidentCredential"])
    shot("added")
    write("#label", "Again")
    click("#add button")
    idle()
    check("the same device is not added twice", "has a passkey for your account already" in text("#problem") and len(keys(d)) == 1)

    click("#leave")
    idle()
    check("signing out ends it", shown("#outside"))
    go()
    check("and a new page knows nothing", shown("#outside"))
    click("#use")
    idle()
    check("the passkey signs in without a name or a password", shown("#inside") and user in text("#account"))
    go()
    check("the visit lasts over a new page", shown("#inside"))

    # Another authenticator, whose owner does not pass its check.
    click("#leave")
    idle()
    call("POST", f"{session}/webauthn/authenticator/{d}/uv", {"isUserVerified": False})
    click("#use")
    idle()
    check("without the fingerprint or PIN there is no sign-in", shown("#outside") and text("#problem") != "")
    call("POST", f"{session}/webauthn/authenticator/{d}/uv", {"isUserVerified": True})
    click("#use")
    idle()

    click("li button")
    check("removing asks first", text("li .row").split() == ["Keep", "it", "Remove", "it"])
    shot("remove")
    click("li .row .main")
    idle()
    check("a passkey is removed", shown("#none") and "Removed" in text("#news"))
    click("#leave")
    idle()
    click("#use")
    idle()
    check("and does not sign in any more", shown("#outside") and "may have been removed" in text("#problem"))

    check("nothing keeps the focus from a keyboard", js("return document.activeElement && document.activeElement !== document.body;"))
    said = js("return fetch('/account/state', {method: 'POST', headers: {'Content-Type': 'text/plain'}, body: '{}'}).then(r => r.status);")
    check("a request of another kind is refused", said == 415)
    by_password()
    write("#label", "Left behind")
    click("#add button")
    idle()
    check("another passkey takes its place", text("li strong") == "Left behind")
finally:
    call("DELETE", session)
print(f"{fails} failed")
sys.exit(1 if fails else 0)
