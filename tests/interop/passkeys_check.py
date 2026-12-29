"""Use the account site as a person does, in a browser steered over WebDriver.

Usage: passkeys_check.py BROWSER DRIVER_URL SITE USER PASSWORD
"""
import sys

from browser import by_password, call, check, click, device, finish, go, idle, js, keys, session, shot, shown, text, write

user, password = sys.argv[4:6]

try:
    d = device()
    go()
    check("the page opens over TLS that the browser checked, and asks for a sign-in", shown("#use") and shown("#password") and js("return isSecureContext;"))
    shot("sign-in")
    click("#use")
    idle()
    check("without a passkey nothing happens, and the page says so", text("#problem").startswith("Nothing was done") and shown("#outside"))
    by_password(user, "wrong")
    check("a wrong password is refused", text("#problem") .startswith("The name or the password is wrong") and js("return document.querySelector('#word').value") == "")
    by_password(user, password)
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
    by_password(user, password)
    write("#label", "Left behind")
    click("#add button")
    idle()
    check("another passkey takes its place", text("li strong") == "Left behind")
finally:
    call("DELETE", session)
finish()
