#!/bin/bash
# Web applications that sign people in: Apache with mod_auth_openidc, and two browsers, in a container.
#   tests/interop/openid.sh LAB OFFSET
# The lab has to run with passkeys=true and openid=true. DOCKER names the docker command.
set -u
export LAB=$1 OFFSET=$2
cd "$(dirname "$0")/../.." || exit 1
export bw=$PWD/build/bloodwood BLOODWOOD_HOME=$LAB
docker=${DOCKER:-docker}
work=tests/interop/work/$OFFSET
export work
fails=0
check() {
    local name=$1; shift
    if out=$("$@" 2>&1); then echo "ok    $name"; else echo "FAIL  $name"; echo "$out" | sed 's/^/      /' | tail -8; fails=$((fails + 1)); fi
}
t() { bash -c "$1"; }
mkdir -p "$work"
check "an application is added, and its secret is shown once" t '$bw app add wiki https://wiki.example.test:9443/cb --title "The Wiki" | sed -n "s/^Its secret.*: //p" > $work/wiki.secret && [ $(wc -c < $work/wiki.secret) = 44 ] && ! $bw app list | grep -qF "$(cat $work/wiki.secret)"'
check "another one is for a group only" t '$bw app add vault https://vault.example.test:9444/cb --title "The Vault" --group staff | sed -n "s/^Its secret.*: //p" > $work/vault.secret && $bw app list | grep -q "only for  staff"'
check "addresses that others could listen on are refused" t '! $bw app add bad http://wiki.example.test/cb && ! $bw app add Bad https://wiki.example.test/cb && ! $bw app add bad && ! $bw app list | grep -q bad'
check "a new secret replaces the old one" t 'old=$(cat $work/wiki.secret); $bw app secret wiki | sed -n "s/^The new one.*: //p" > $work/wiki.secret && [ $(wc -c < $work/wiki.secret) = 44 ] && [ "$old" != "$(cat $work/wiki.secret)" ]'
# The applications' own authority. The server goes to them by itself, so it has to know who vouches for them.
# "localhost" is how this machine reaches the container.
apps() {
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
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout "$work/apps-ca.key" -out "$work/apps-ca.pem" -days 5 -subj "/CN=Test applications" -config "$work/apps.conf" -extensions authority &&
        openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout "$work/apps.key" -out "$work/apps.csr" -subj "/CN=wiki.example.test" -config "$work/apps.conf" &&
        openssl x509 -req -in "$work/apps.csr" -CA "$work/apps-ca.pem" -CAkey "$work/apps-ca.key" -CAcreateserial -days 5 -extfile "$work/apps.conf" -extensions site -out "$work/apps.pem"
}
check "the applications have certificates" apps
wiki=$((OFFSET + 9443)) vault=$((OFFSET + 9444))
check "the applications hear of sign-outs, at an address of their own" t '$bw app set wiki --sign-out "https://localhost:'$wiki'/cb?logout=backchannel" --after-sign-out https://wiki.example.test:9443/bye && $bw app set vault --sign-out "https://localhost:'$vault'/cb?logout=backchannel" && $bw app list | grep -q "hears of sign-outs at  https://localhost:'$wiki'/cb"'
check "not at one that nobody can vouch for" t '! $bw app set wiki --sign-out http://localhost/x && ! $bw app set wiki --sign-out https://127.0.0.1/x && ! $bw app set wiki && ! $bw app set nobody --sign-out none && $bw app list | grep -q "after a sign-out to  https://wiki.example.test:9443/bye"'
$bw user set ann mail=ann@corp.example.test > /dev/null || fails=$((fails + 1))
name=bloodwood-openid-$$
( sleep "${SUITE_LIMIT:-120}" & s=$!; trap 'kill $s; exit' TERM; wait $s; $docker rm -f "$name" ) > /dev/null 2>&1 &
guard=$!
# The browsers ask for things that only an administrator can do, by leaving a file in the container. This does them.
asked() { $docker exec "$name" test -e "/talk/$1" 2> /dev/null; }
answer() { $docker exec "$name" touch "/talk/$1.done"; }
(
    end=$((SECONDS + ${SUITE_LIMIT:-120}))
    # Only after the server has found that it cannot trust them yet.
    until asked trust && grep -q "cannot be told of a sign-out yet" "$LAB/server.log"; do [ $SECONDS -lt $end ] || exit; sleep 0.5; done
    cp "$work/apps-ca.pem" "$LAB/tls/new.pem" && mv "$LAB/tls/new.pem" "$LAB/tls/applications.pem" && answer trust
    until asked disable; do [ $SECONDS -lt $end ] || exit; sleep 0.5; done
    $bw app sessions --user bob > "$work/bob.there"
    $bw user disable bob && answer disable
) > /dev/null 2>&1 &
helper=$!
$docker run --rm --tmpfs /tmp:exec --shm-size=1g --name "$name" --hostname client1 -e BLOODWOOD_OFFSET="$OFFSET" -v "$PWD/tests/interop:/t:ro" -p "127.0.0.1:$wiki:9443" -p "127.0.0.1:$vault:9444" bloodwood-browsers bash /t/linux-openid.sh || fails=$((fails + 1))
{ kill $guard $helper; wait $guard $helper; } 2>/dev/null
check "the server says who signed in where, and who was turned away" t 'grep -q "'"'ann' signed in to the application 'vault'"'" $LAB/server.log && grep -q "'"'bob' may not use the application 'vault'"'" $LAB/server.log'
check "it says which applications were told, and which it could not trust at first" t 'grep -q "the application '"'wiki'"' was told that a session is over" $LAB/server.log && grep -q "the application '"'vault'"' was told" $LAB/server.log && grep -q "cannot be told of a sign-out yet: localhost has a certificate from an authority that is not trusted here" $LAB/server.log && grep -q "'"'bob' is signed out: the account may not sign in any more"'" $LAB/server.log'
# By hand, against a web server that shows the certificate of somebody else, and one with old TLS only.
sed 's/^subjectAltName.*/subjectAltName = DNS:other.example.test/' "$work/apps.conf" > "$work/other.conf"
openssl x509 -req -in "$work/apps.csr" -CA "$work/apps-ca.pem" -CAkey "$work/apps-ca.key" -CAcreateserial -days 5 -extfile "$work/other.conf" -extensions site -out "$work/other.pem" 2> /dev/null
told_by() { # certificate, words to find, more for the web server
    openssl s_server -accept "127.0.0.1:$((OFFSET + 9445))" -cert "$1" -key "$work/apps.key" -quiet $3 > "$work/s_server.log" 2>&1 < /dev/null & local web=$!
    for _ in $(seq 20); do nc -z 127.0.0.1 $((OFFSET + 9445)) 2> /dev/null && break; sleep 0.1; done
    printf 'wiki\nhttps://localhost:%s/x\ntoken\n' $((OFFSET + 9445)) > "$work/notice"
    $bw tell-application --home "$LAB" < "$work/notice" > "$work/told.log" 2>&1
    kill $web; wait $web 2> /dev/null
    cat "$work/told.log"; grep -q "$2" "$work/told.log"
}
check "an administrator sees who is signed in where" t 'grep -q "^wiki  bob  signed in 2" $work/bob.there && now=$($bw app sessions --user bob) && ! grep -q "^wiki" <<< "$now" && $bw app sessions vault | grep -q "^Nobody" && ! $bw app sessions --user nobody && ! $bw app sessions'
check "a certificate for another name is not taken" told_by "$work/other.pem" "is for another name" ""
check "nor is old TLS" told_by "$work/apps.pem" "has to offer TLS 1.3" "-no_tls1_3"
check "no program that tells applications is left behind" t 'for _ in $(seq 20); do ps -axo ppid=,stat= | grep -qE "^ *$(cat "$LAB.pid") " || exit 0; sleep 0.5; done; ps -axo ppid=,pid=,stat=,command= | grep -E "^ *$(cat "$LAB.pid") "; exit 1'
check "an application is deleted" t '$bw app delete vault && ! $bw app list | grep -q vault'
echo "$fails failed"
exit $((fails > 0))
