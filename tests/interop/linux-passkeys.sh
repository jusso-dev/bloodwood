#!/bin/bash
# The account site in two real browsers, each with an authenticator that the browser itself plays
# (WebAuthn section 11). Runs inside the browser container.
. "$(dirname "$0")/linux-browsers.sh"
start_drivers
use() { # browser, driver's port, user, password
    su visitor -c "python3 /t/passkeys_check.py $1 http://127.0.0.1:$2 https://$NAME:$PORT $3 $4" > "/tmp/$1.out" 2>&1
}
use Chromium 9515 ann New-Gum-Leaf-99 & one=$!
use Firefox 4444 bob Blue-Gum-Leaf-88 & two=$!
bad=0
wait $one || { bad=1; tail -5 /tmp/chrome.log; }
wait $two || { bad=1; tail -5 /tmp/firefox.log; }
cat /tmp/Chromium.out /tmp/Firefox.out
exit $bad
