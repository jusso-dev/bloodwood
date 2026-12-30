#!/bin/bash
# Two servers, one address for web applications, and Apache with mod_auth_openidc that only knows the address. The
# first server is killed while somebody is signed in, and the second takes over.
#   tests/interop/takeover.sh LAB OFFSET SECOND_LAB SECOND_OFFSET
# The lab has to run with passkeys=true and openid=true. DOCKER names the docker command.
set -u
export A=$1 OFFSET=$2 B=$3 OFFSET2=$4
cd "$(dirname "$0")/../.." || exit 1
export bw=$PWD/build/bloodwood BLOODWOOD_HOME=$A
docker=${DOCKER:-docker}
export work=tests/interop/work/$OFFSET shared=https://id.corp.example.test:$((OFFSET + 10443))
fails=0
check() {
    local name=$1; shift
    if out=$("$@" 2>&1); then echo "ok    $name"; else echo "FAIL  $name"; echo "$out" | sed 's/^/      /' | tail -8; fails=$((fails + 1)); fi
}
t() { bash -c "$1"; }
soon() { for _ in $(seq 60); do bash -c "$1" > /dev/null 2>&1 && return 0; sleep 0.5; done; bash -c "$1"; }
export -f soon
. tests/interop/signal.sh
name=bloodwood-takeover-$$
stop() { signal_lab "$B"; rm -f "$B.pid"; }
trap stop EXIT
if [ -e "$B" ]; then [ -f "$B/.interop-lab" ] || { echo "$B exists and is not a test lab" >&2; exit 1; }; rm -rf "$B"; fi
mkdir -p "$work"
second() {
    echo 'Red-Gum-Sap-2027' | $bw join --server dc1.corp.example.test --address 127.0.0.1:$((OFFSET + 10636)) --ca "$A/tls/ca.pem" --host dc2 --port-offset "$OFFSET2" --home "$B" || return 1
    touch "$B/.interop-lab"
    sed -i.bak "s/^replicate_seconds.*/replicate_seconds = 1/; s/^passkeys = .*/passkeys = true/; s/^openid = .*/openid = true/" "$B/bloodwood.conf"
    $bw serve --home "$B" >> "$B/server.log" 2>&1 &
    echo $! > "$B.pid"
    soon '[ -S "$B/ldapi" ] && $bw roles --home "$B"'
}
check "a second server joins" second
check "the applications get an address that belongs to no server" t '$bw app address $shared | grep -q "looked after by this server"'
check "the second server could take over" soon '$bw app address --home "$B" | grep -q "dc2.corp.example.test, can look after it"'
cat > "$work/apps.conf" <<CONF
[req]
distinguished_name = name
[name]
[authority]
basicConstraints = critical,CA:TRUE
keyUsage = critical,keyCertSign
subjectKeyIdentifier = hash
[site]
subjectAltName = DNS:wiki.example.test,DNS:vault.example.test,DNS:localhost
extendedKeyUsage = serverAuth
CONF
certificates() {
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout "$work/apps-ca.key" -out "$work/apps-ca.pem" -days 5 -subj "/CN=Test applications" -config "$work/apps.conf" -extensions authority &&
        openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout "$work/apps.key" -out "$work/apps.csr" -subj "/CN=wiki.example.test" -config "$work/apps.conf" &&
        openssl x509 -req -in "$work/apps.csr" -CA "$work/apps-ca.pem" -CAkey "$work/apps-ca.key" -CAcreateserial -days 5 -extfile "$work/apps.conf" -extensions site -out "$work/apps.pem" &&
        cp "$work/apps-ca.pem" "$A/tls/applications.pem" && cp "$work/apps-ca.pem" "$B/tls/applications.pem" && cp "$B/tls/ca.pem" "$work/ca2.pem"
}
check "the applications have certificates that both servers trust" certificates
n=9443
for app in wiki vault; do
    $bw app add $app "https://$app.example.test:$n/cb" --title "The $app" --sign-out "https://localhost:$((OFFSET + n))/cb?logout=backchannel" | sed -n 's/^Its secret.*: //p' > "$work/$app.secret"
    n=$((n + 1))
done
check "both servers know them" soon '$bw app list --home "$B" | grep -q "^vault"'
( sleep "${SUITE_LIMIT:-120}" & s=$!; trap 'kill $s; exit' TERM; wait $s; $docker rm -f "$name" ) > /dev/null 2>&1 &
guard=$!
asked() { $docker exec "$name" test -e "/talk/$1" 2> /dev/null; }
answer() { $docker exec "$name" touch "/talk/$1.done"; }
(
    end=$((SECONDS + ${SUITE_LIMIT:-120}))
    wait_for() { until asked "$1"; do [ $SECONDS -lt $end ] || exit; sleep 0.5; done; }
    wait_for lose
    $bw app sessions wiki --home "$B" > "$work/copied"
    kill -9 "$(cat "$A.pid")"
    $bw roles take web --home "$B" > "$work/without" 2>&1
    $bw roles take all --seize --home "$B" > "$work/seized" 2>&1
    # What the name in DNS does elsewhere.
    $docker exec "$name" touch /talk/second && sleep 1 && answer lose
    wait_for disable
    $bw user disable ann --home "$B" && answer disable
) > /dev/null 2>&1 &
helper=$!
$docker run --rm --tmpfs /tmp:exec --shm-size=1g --name "$name" --hostname client1 -e BLOODWOOD_OFFSET="$OFFSET" -e SECOND="$OFFSET2" -v "$PWD/tests/interop:/t:ro" -p "127.0.0.1:$((OFFSET + 9443)):9443" -p "127.0.0.1:$((OFFSET + 9444)):9444" bloodwood-browsers bash /t/linux-takeover.sh || fails=$((fails + 1))
{ kill $guard $helper; wait $guard $helper; } 2>/dev/null
check "the second server had a copy of the session" t 'grep -q "^wiki  ann  signed in 2" $work/copied'
check "the address does not move before somebody says that the first one is lost" t 'grep -q "dc1" $work/without && ! grep -q "moved here" $work/without'
check "taking every role of the lost server takes it along" t 'grep -q "web.*seized" $work/seized'
check "the second server told the applications" soon 'grep -q "the application .wiki. was told that a session is over" $B/server.log'
echo "$fails failed"
exit $((fails > 0))
