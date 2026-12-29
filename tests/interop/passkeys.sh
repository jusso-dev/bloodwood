#!/bin/bash
# The account site: two browsers in a container (linux-passkeys.sh), then the administrator's side here.
#   tests/interop/passkeys.sh LAB OFFSET
# The lab has to run with passkeys=true. DOCKER names the docker command.
set -u
export LAB=$1 OFFSET=$2
cd "$(dirname "$0")/../.." || exit 1
export bw=$PWD/build/bloodwood BLOODWOOD_HOME=$LAB
docker=${DOCKER:-docker}
fails=0
check() {
    local name=$1; shift
    if out=$("$@" 2>&1); then echo "ok    $name"; else echo "FAIL  $name"; echo "$out" | sed 's/^/      /' | tail -8; fails=$((fails + 1)); fi
}
t() { bash -c "$1"; }
name=bloodwood-passkeys-$$
( sleep "${SUITE_LIMIT:-120}" & s=$!; trap 'kill $s; exit' TERM; wait $s; $docker rm -f "$name" ) > /dev/null 2>&1 &
guard=$!
$docker run --rm --tmpfs /tmp:exec --shm-size=1g --name "$name" --hostname client1 -e BLOODWOOD_OFFSET="$OFFSET" -v "$PWD/tests/interop:/t:ro" bloodwood-browsers bash /t/linux-passkeys.sh || fails=$((fails + 1))
{ kill $guard; wait $guard; } 2>/dev/null
# The browsers left one passkey for each of the two.
check "an administrator sees somebody's passkeys" t '$bw passkey list ann | grep -E "^[0-9a-f]{16}  added 20.*on one device  Left behind$"'
check "one that is not there cannot be removed" t '! $bw passkey remove ann 0123456789abcdef && $bw passkey list ann | grep -q "Left behind"'
check "one is removed by its ID" t '$bw passkey remove ann "$($bw passkey list ann | cut -c1-16)" && $bw passkey list ann | grep -q "ann has no passkeys"'
check "all of somebody's are removed" t '$bw passkey list bob | grep -q "Left behind" && $bw passkey remove bob all && $bw passkey list bob | grep -q "bob has no passkeys"'
check "the server says who added and used them" t 'grep -q "'"'ann' added the passkey 'Left behind'"'" $LAB/server.log && grep -q "'"'bob' signed in to the account site with a passkey"'" $LAB/server.log'
check "Kerberos over HTTPS stays off on the same port" python3 -I - "$((10443 + OFFSET))" "$LAB/tls/ca.pem" <<'P'
import socket, ssl, sys
c = ssl.create_default_context(cafile=sys.argv[2])
s = c.wrap_socket(socket.create_connection(("127.0.0.1", int(sys.argv[1])), 10), server_hostname="dc1.corp.example.test")
s.sendall(b"POST /KdcProxy HTTP/1.1\r\nHost: dc1.corp.example.test\r\nContent-Type: application/kerberos\r\nContent-Length: 1\r\n\r\n0")
got = s.recv(100)
print(got)
sys.exit(not got.startswith(b"HTTP/1.1 404"))
P
echo "$fails failed"
exit $((fails > 0))
