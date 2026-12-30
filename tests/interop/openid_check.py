"""Visit web applications that sign people in through the server, in a browser steered over WebDriver.

Usage: openid_check.py BROWSER DRIVER_URL SITE USER PASSWORD yes|no    (whether the user is in the group)
"""
import os
import sys
import time
import urllib.parse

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


def out_of(url):
    """Whether the application lets go of its own session, so that the server's page asks. It hears of a sign-out
    a moment later, and a visit before that starts with the old session."""
    for _ in range(40):
        visit(url)
        if until(lambda: js("return location.origin;") == site or "user=" in body(), 5) and js("return location.origin;") == site:
            return asked()
        time.sleep(0.5)
    return False


def please(what):
    """Have the test's other half do something that takes an administrator."""
    open(f"/talk/{what}", "w").close()
    return until(lambda: os.path.exists(f"/talk/{what}.done"))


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
    check("the server learns whom to trust", please("trust"))
    if member:
        check("signing out at the server signs out of one application", out_of(VAULT))
    check("signing out at the server signs out of " + ("the other one" if member else "the application"), out_of(WIKI))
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

    # The application's own way out. It shows which session it means, so nobody has to be asked.
    visit("https://wiki.example.test:9443/cb?logout=" + urllib.parse.quote("https://wiki.example.test:9443/bye", safe=""))
    check("signing out in the application comes back to it", until(lambda: "signed out of the wiki" in body()))
    go()
    check("and has signed out here as well", shown("#outside"))

    # A link from anywhere: the person is asked.
    click("#use")
    idle()
    visit(f"{site}/openid/logout?client_id=wiki")
    check("a link to sign out asks first", until(lambda: shown("#go")) and text("#byetitle") == "Sign out?" and "The Wiki" in text("#byetext"))
    shot("sign-out")
    click("#stay")
    check("and staying signed in is possible", until(lambda: shown("#inside")))
    visit(f"{site}/openid/logout?client_id=wiki")
    until(lambda: shown("#go"))
    click("#go")
    check("or signing out", until(lambda: text("#byetitle") == "You are signed out"))
    visit(f"{site}/openid/logout?client_id=wiki&post_logout_redirect_uri=https%3A%2F%2Fevil.example.test%2F")
    check("but it leads nowhere else", until(lambda: "is not registered for the address" in text("#problem")) and js("return location.origin;") == site)

    if not member:
        visit(WIKI)
        until(lambda: shown("#name"))
        write("#name", user)
        write("#word", password)
        click("#password button")
        check("signed in once more", at_app("wiki"))
        check("an account that is switched off is out of the application too", please("disable") and out_of(WIKI))

    visit(f"{site}/openid/authorize?client_id=wiki&redirect_uri=https%3A%2F%2Fevil.example.test%2Fcb&response_type=code&scope=openid")
    check("a link that leads elsewhere ends at the server", until(lambda: "is not registered for the address" in text("#problem")) and js("return location.origin;") == site)
finally:
    call("DELETE", session)
finish()
