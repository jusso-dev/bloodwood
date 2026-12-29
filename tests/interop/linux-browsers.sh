# Shared by the suites that run in the browser container: the way to the server, trust in its certificate, and
# the two browsers' drivers.
set -u
HOST=${BLOODWOOD_HOST:-192.168.5.2} O=${BLOODWOOD_OFFSET:-0}
PORT=$((10443 + O)) NAME=dc1.corp.example.test
echo "127.0.0.1 $NAME" >> /etc/hosts
socat "TCP4-LISTEN:$PORT,bind=127.0.0.1,fork,reuseaddr" "TCP4:$HOST:$PORT" &
useradd -m visitor
su visitor -c "mkdir -p ~/.pki/nssdb && certutil -N -d sql:\$HOME/.pki/nssdb --empty-password"
# Each browser learns an authority in its own way. Nothing here skips the check of a certificate.
authorities=
trust() { # name, file
    su visitor -c "certutil -A -d sql:\$HOME/.pki/nssdb -n $1 -t C,, -i $2"
    authorities="$authorities${authorities:+,}\"$2\""
    mkdir -p /etc/firefox/policies
    printf '{"policies":{"Certificates":{"Install":[%s]}}}' "$authorities" > /etc/firefox/policies/policies.json
}
ca=/etc/lab-ca.pem
install -m 644 "/t/work/$O/ca.pem" $ca
trust lab $ca
mkdir -p /tmp/shots; chmod 777 /tmp/shots
start_drivers() {
    su visitor -c "chromedriver --port=9515" > /tmp/chrome.log 2>&1 &
    su visitor -c "geckodriver --port 4444" > /tmp/firefox.log 2>&1 &
    for p in 9515 4444; do for _ in $(seq 1 40); do (exec 3<> "/dev/tcp/127.0.0.1/$p") 2>/dev/null && break; sleep 0.25; done; done
}
