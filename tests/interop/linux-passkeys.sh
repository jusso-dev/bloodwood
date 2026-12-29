#!/bin/bash
# The account site in two real browsers, each with an authenticator that the browser itself plays
# (WebAuthn section 11). Runs inside the browser container.
set -u
HOST=${BLOODWOOD_HOST:-192.168.5.2} O=${BLOODWOOD_OFFSET:-0}
PORT=$((10443 + O)) NAME=dc1.corp.example.test
echo "127.0.0.1 $NAME" >> /etc/hosts
socat "TCP4-LISTEN:$PORT,bind=127.0.0.1,fork,reuseaddr" "TCP4:$HOST:$PORT" &
useradd -m visitor
# Each browser gets the lab's authority in its own way. Nothing here skips the check of a certificate.
ca=/etc/lab-ca.pem
install -m 644 "/t/work/$O/ca.pem" $ca
su visitor -c "mkdir -p ~/.pki/nssdb && certutil -N -d sql:\$HOME/.pki/nssdb --empty-password && certutil -A -d sql:\$HOME/.pki/nssdb -n lab -t C,, -i $ca"
mkdir -p /etc/firefox/policies
printf '{"policies":{"Certificates":{"Install":["%s"]}}}' "$ca" > /etc/firefox/policies/policies.json
su visitor -c "chromedriver --port=9515" > /tmp/chrome.log 2>&1 &
su visitor -c "geckodriver --port 4444" > /tmp/firefox.log 2>&1 &
for p in 9515 4444; do for _ in $(seq 1 40); do (exec 3<> "/dev/tcp/127.0.0.1/$p") 2>/dev/null && break; sleep 0.25; done; done
mkdir -p /tmp/shots; chmod 777 /tmp/shots
use() { # browser, driver's port, user, password
    su visitor -c "python3 -I /t/passkeys_check.py $1 http://127.0.0.1:$2 https://$NAME:$PORT $3 $4" > "/tmp/$1.out" 2>&1
}
use Chromium 9515 ann New-Gum-Leaf-99 & one=$!
use Firefox 4444 bob Blue-Gum-Leaf-88 & two=$!
bad=0
wait $one || { bad=1; tail -5 /tmp/chrome.log; }
wait $two || { bad=1; tail -5 /tmp/firefox.log; }
cat /tmp/Chromium.out /tmp/Firefox.out
exit $bad
