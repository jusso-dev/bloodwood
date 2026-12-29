#!/bin/bash
# Two servers of one domain that pass the operations master roles between them. This part runs on
# the host, where the servers are, and starts linux-roles.sh in the client container for each stage.
#   tests/interop/roles.sh LAB OFFSET SECOND_DIR SECOND_OFFSET
set -u
A=$1 OA=$2 B=$3 OB=$4
cd "$(dirname "$0")/../.." || exit 1
bw=build/bloodwood
bad=0
stage() {
    ${DOCKER:-docker} run --rm --tmpfs /tmp:exec --name "bloodwood-roles-$1-$$" --hostname client1 -e BLOODWOOD_OFFSET="$OA" -e SECOND_OFFSET="$OB" \
        -v "$PWD/tests/interop:/t:ro" bloodwood-interop timeout 100 bash /t/linux-roles.sh "$1" || bad=1
}
expect() { local name=$1 out; shift; if out=$(timeout 60 bash -c '"$@"' _ "$@" 2>&1); then echo "ok    $name"; else echo "FAIL  $name"; echo "$out" | sed 's/^/      /' | tail -8; bad=1; fi; }
no() { ! "$@"; }
soon() { for _ in $(seq 1 60); do "$@" > /dev/null 2>&1 && return 0; sleep 0.25; done; "$@"; }
serve() {
    $bw serve --home "$1" >> "$1/server.log" 2>&1 &
    echo $! > "$1.pid"
    for _ in $(seq 1 30); do [ -S "$1/ldapi" ] && break; sleep 0.2; done
}
. tests/interop/signal.sh
halt() { signal_lab "$1"; rm -f "$1.pid"; sleep 1.2; }
trap 'halt "$B"; halt "$A-c"' EXIT
holds() { [ "$($bw roles --home "$1" | grep -c "CN=$2,")" = "$3" ]; }

export bw; export -f holds soon no

if [ -e "$B" ]; then [ -f "$B/.interop-lab" ] || { echo "$B exists and is not a test lab" >&2; exit 1; }; rm -rf "$B"; fi
echo Red-Gum-Sap-2027 | $bw join --server dc1.corp.example.test --address "127.0.0.1:$((10636 + OA))" --ca "$A/tls/ca.pem" --host dc2 --port-offset "$OB" --home "$B" > /dev/null || exit 1
touch "$B/.interop-lab"
sed -i.bak "s/^replicate_seconds.*/replicate_seconds = 1/" "$B/bloodwood.conf"
# A third server that also joins through the first one, and so starts out knowing nothing of the second.
C=$A-c
rm -rf "$C"
echo Red-Gum-Sap-2027 | $bw join --server dc1.corp.example.test --address "127.0.0.1:$((10636 + OA))" --ca "$A/tls/ca.pem" --host dc3 --port-offset "$((OA + 250))" --home "$C" > /dev/null || exit 1
touch "$C/.interop-lab"
sed -i.bak "s/^replicate_seconds.*/replicate_seconds = 1/" "$C/bloodwood.conf"
serve "$B"
serve "$C"
# In the container the second server is at 127.0.0.2, so that is what DNS should say. The second server
# wrote its own address while it joined. Another record made in the same second on the first server would
# be a tie, which either can win, so wait until that one has arrived and change it.
dc2_is() { [ "$(dig @127.0.0.1 -p $((10053 + OA)) +short dc2.corp.example.test A)" = "$1" ]; }
export OA; export -f dc2_is
expect "the second server's address arrives" soon dc2_is 127.0.0.1
$bw dns add corp.example.test dc2 A 127.0.0.2 --home "$A" > /dev/null
expect "it can be changed" $bw dns remove corp.example.test dc2 A 127.0.0.1 --home "$A"
expect "and is" dc2_is 127.0.0.2
expect "the first server holds every role" holds "$A" DC1 5
expect "both servers know it" soon holds "$B" DC1 5

# The edit lands on the first server moments before the role moves, so the move has to bring it.
S=$A/sysvol/corp.example.test/scripts
echo late > "$S/late.cmd"
expect "the PDC emulator role moves on the command line" $bw roles take pdc --home "$B"
expect "the files moved with it" grep -q late "$B/sysvol/corp.example.test/scripts/late.cmd"
expect "the other server follows" soon holds "$A" DC2 1
echo newer > "$B/sysvol/corp.example.test/scripts/late.cmd"
expect "files now travel the other way" soon grep -q newer "$S/late.cmd"
expect "a server that joined elsewhere copies from the new holder" soon grep -q newer "$C/sysvol/corp.example.test/scripts/late.cmd"
expect "and replicates with it directly" sh -c "$bw repl --home '$C' | grep -q 'pulls from  dc2.*in step'"
expect "taking it again changes nothing" $bw roles take pdc --home "$B"
stage move
expect "both servers agree in the end" soon holds "$A" DC2 5
expect "the second server agrees" holds "$B" DC2 5

expect "that server takes a role straight from the holder" $bw roles take rid --home "$C"
expect "and gives it back" $bw roles take rid --home "$B"
# A holder that takes the connection and then says nothing is slow, not gone.
signal_lab "$B" STOP
expect "a role is not seized from a holder that is only slow" sh -c "! $bw roles take rid --seize --home '$C' 2> '$C/why' && grep -q 'did not answer' '$C/why'"
signal_lab "$B" CONT
expect "the slow holder still has it" holds "$B" DC2 5
# The others know only the old port, so the server has to tell them.
halt "$B"
sed -i.bak "s/^ldaps_port = .*/ldaps_port = $((10700 + OB))/" "$B/bloodwood.conf"
serve "$B"
echo Tall-Tree-Moss-41 | $bw user add mover --home "$B" > /dev/null || bad=1
expect "a server that moved to another port is found again" soon sh -c "$bw user show mover --home '$A' && $bw user show mover --home '$C'"
halt "$C"
halt "$B"
expect "a role cannot be moved from a server that is down" no $bw roles take rid --home "$A"
expect "the client is told why" sh -c "$bw roles take rid --home '$A' 2>&1 | grep -q 'Cannot connect\|did not answer'"
stage alone
expect "every role is seized on the command line" $bw roles take all --seize --home "$A"
expect "the first server holds them all" holds "$A" DC1 5
echo Tall-Tree-Moss-42 | $bw user add newcomer --home "$A" > /dev/null || bad=1
serve "$B"
expect "the server that lost them finds out and gives way" soon holds "$B" DC1 5
echo Tall-Tree-Moss-43 | $bw user add latecomer --home "$B" > /dev/null || bad=1
sid() { $bw search "(sAMAccountName=$1)" objectSid --home "$2" | grep -i '^ *objectSid'; }
two_sids() { local x y; x=$(sid newcomer "$1") y=$(sid latecomer "$1"); [ -n "$x" ] && [ -n "$y" ] && [ "$x" != "$y" ]; }
export -f sid two_sids
expect "both servers still make accounts, with different SIDs" soon two_sids "$A"
expect "the second server has both too" soon two_sids "$B"

# A holder that starts alone cannot know whether its roles were seized while it was away.
halt "$B"
halt "$A"
serve "$A"
expect "a holder that starts alone does not act in its roles" sh -c "! $bw roles take rid --home '$A' 2> '$A/why' && grep -q 'not heard from' '$A/why' && ! $bw set 'CN=Common-Name,CN=Schema,CN=Configuration,DC=corp,DC=example,DC=test' adminDescription=x --home '$A'"
expect "until an administrator says so" $bw roles take rid schema --seize --home "$A"
expect "then it does" $bw set 'CN=Common-Name,CN=Schema,CN=Configuration,DC=corp,DC=example,DC=test' adminDescription=x --home "$A"
serve "$B"
expect "hearing from the other server settles the rest" soon $bw roles take pdc --home "$A"

# The other server is gone for good, and is removed while the holder waits for it.
halt "$B"
halt "$A"
serve "$A"
expect "a lone holder waits again" no $bw roles take pdc --home "$A"
OL=${OPENLDAP_BIN:-/opt/homebrew/opt/openldap/bin}; [ -d "$OL" ] || OL=/usr/bin
for dn in "CN=DC2,CN=Servers,CN=Default-First-Site-Name,CN=Sites,CN=Configuration" "CN=DC3,CN=Servers,CN=Default-First-Site-Name,CN=Sites,CN=Configuration"; do
    LDAPTLS_CACERT="$A/tls/ca.pem" LDAPTLS_REQCERT=allow "$OL/ldapdelete" -r -x -H "ldaps://127.0.0.1:$((10636 + OA))" -D administrator@corp.example.test -w Red-Gum-Sap-2027 "$dn,DC=corp,DC=example,DC=test"
done
expect "it stops waiting once the others are removed" soon $bw roles take pdc --home "$A"
exit $bad
