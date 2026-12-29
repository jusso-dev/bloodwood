"""Visit web applications that sign people in through the server, in a browser steered over WebDriver.

Usage: openid_check.py BROWSER DRIVER_URL SITE USER PASSWORD yes|no    (whether the user is in the group)
"""
import sys

from browser import call, check, click, device, finish, go, idle, js, session, shot, shown, site, text, until, write

user, password, member = sys.argv[4], sys.argv[5], sys.argv[6] == "yes"
WIKI, VAULT = "https://wiki.example.test:9443/who", "https://vault.example.test:9444/who"


def visit(url):
    call("POST", session + "/url", {"url": url})


def body():
    """What the page says: nothing while one page gives way to the next, for which Firefox answers null."""
    return js("return document.body ? document.body.innerText : '';") or ""


def at_app(name):
    """Wait until the application shows who came."""
    return until(lambda: f"site={name}.example.test user=" in body())


def asked():
    """Wait until the server's page asks for a sign-in."""
    return until(lambda: shown("#outside")) and js("return location.origin;") == site


try:
    device()
    visit(WIKI)
    check("an application sends people to the server's page, which names it", asked() and text("#title") == "Sign in to The Wiki")
    shot("application")
    write("#name", user)
    write("#word", password)
    click("#password button")
    here = at_app("wiki")
    said = body()
    check("and learns who they are", here and f"user={user}\n" in said and f"OIDC_CLAIM_preferred_username={user}" in said and "OIDC_CLAIM_amr=pwd" in said)
    check("with their groups", ("staff" in said.split("OIDC_CLAIM_groups=")[1].split("\n")[0]) == member and "Domain Users" in said)
    check("and their address, if they have one", ("OIDC_CLAIM_email=ann@corp.example.test" in said) == (user == "ann"))

    visit(VAULT)
    if member:
        check("the next application asks for nothing", at_app("vault") and f"user={user}\n" in body())
    else:
        # The reason is in the server's log. This module shows another one, because it takes the "iss" that RFC 9207
        # asks for in a refusal for the start of a sign-in.
        check("an application for a group turns others away", until(lambda: "turned away: " in body()) and "user=" not in body())

    # Signed out at the server, and with a passkey the next time.
    go()
    check("the account page knows them too", shown("#inside"))
    cookie = [c for c in call("GET", session + "/cookie") if c["name"] == "__Host-bloodwood"]
    check("its cookie is for this server and no script", len(cookie) == 1 and cookie[0]["httpOnly"] and cookie[0]["secure"] and cookie[0].get("sameSite") == "Strict" and cookie[0]["domain"] == "dc1.corp.example.test")
    write("#label", "For the wiki")
    click("#add button")
    idle()
    click("#leave")
    idle()
    call("DELETE", session + "/cookie")
    visit(WIKI)
    call("DELETE", session + "/cookie")
    visit(WIKI)
    check("without a session at either place the page asks again", asked())
    # The way back fails once, as it does when the page was open for too long.
    js("""const real = window.fetch; let failed = false;
        window.fetch = (to, how) => {
            if (failed || !to.endsWith('/enter')) return real(to, how);
            failed = true;
            // And the server is out of reach for the next request, so the page has to manage alone.
            let once = false;
            const then = window.fetch;
            window.fetch = (a, b) => { if (once) return then(a, b); once = true; return Promise.reject(new Error('gone')); };
            return Promise.resolve(new Response('{"problem": "That took too long."}', { status: 403 }));
        };""")
    click("#use")
    check("when the way back fails the form is there again, with the reason", until(lambda: text("#problem") == "That took too long.") and until(lambda: shown("#use")))
    click("#use")
    check("and a passkey is enough", at_app("wiki") and "OIDC_CLAIM_amr=pop" in body() and f"user={user}\n" in body())

    visit(f"{site}/openid/authorize?client_id=wiki&redirect_uri=https%3A%2F%2Fevil.example.test%2Fcb&response_type=code&scope=openid")
    check("a link that leads elsewhere ends at the server", until(lambda: "is not registered for the address" in text("#problem")) and js("return location.origin;") == site)
finally:
    call("DELETE", session)
finish()
