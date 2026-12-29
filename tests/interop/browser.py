"""Steer a browser over WebDriver, for the suites that use the account site.

The command line starts with BROWSER DRIVER_URL SITE.
"""
import base64
import json
import sys
import time
import urllib.error
import urllib.request

browser, driver, site = sys.argv[1:4]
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


def by_password(user, word):
    write("#name", user)
    write("#word", word)
    click("#password button")
    idle()


def finish():
    print(f"{fails} failed")
    sys.exit(1 if fails else 0)
