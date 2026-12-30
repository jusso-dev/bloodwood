"""Work with two web applications while the server that signs people in is lost and another takes over.

Usage: takeover_check.py BROWSER DRIVER_URL SITE USER PASSWORD
"""
import os
import sys
import time

from browser import call, check, click, finish, js, session, shown, site, text, until, write

user, password = sys.argv[4], sys.argv[5]
WIKI, VAULT = "https://wiki.example.test:9443/who", "https://vault.example.test:9444/who"


def visit(url):
    call("POST", session + "/url", {"url": url})


def body():
    return js("return document.body ? document.body.innerText : '';") or ""


def at_app(name):
    return until(lambda: f"site={name}.example.test user={user} iss={site}" in body())


def asked():
    return until(lambda: shown("#outside")) and js("return location.origin;") == site


def please(what):
    open(f"/talk/{what}", "w").close()
    return until(lambda: os.path.exists(f"/talk/{what}.done"), 60)


def sign_in():
    write("#name", user)
    write("#word", password)
    click("#password button")


try:
    visit(WIKI)
    check("an application sends people to the shared address", asked())
    sign_in()
    check("and knows who they are", at_app("wiki"))
    # The other server gets its copy within a second or two.
    time.sleep(3)
    check("the server is lost, and another takes over", please("lose"))
    visit(WIKI)
    check("whoever is signed in notices nothing", at_app("wiki"))
    visit(VAULT)
    check("the next application asks for a sign-in, at the same address", asked() and text("#title") == "Sign in to The vault")
    sign_in()
    check("and takes what the new server signs, without being started again", at_app("vault"))
    check("an account that is switched off now", please("disable"))

    def out(url):
        visit(url)
        return until(lambda: js("return location.origin;") == site or "user=" in body(), 5) and js("return location.origin;") == site

    for name, url in (("from before the loss", WIKI), ("from after it", VAULT)):
        check(f"is out of the session {name}", until(lambda: out(url), 30))
    asked()
    sign_in()
    check("and does not get back in", until(lambda: text("#problem") != "") and js("return location.origin;") == site)
finally:
    call("DELETE", session)
finish()
