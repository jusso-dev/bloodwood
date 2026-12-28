#!/bin/bash
# Two forests that trust each other. This part runs on the host, where the servers are, and starts
# linux-trust.sh in the client container for each stage. all.sh calls it.
#   tests/interop/trust.sh LAB_A OFFSET_A LAB_B OFFSET_B
set -u
A=$1 OA=$2 B=$3 OB=$4
cd "$(dirname "$0")/../.." || exit 1
bw=build/bloodwood
bad=0
stage() {
    ${DOCKER:-docker} run --rm --tmpfs /tmp:exec --name "bloodwood-trust-$1-$$" --hostname client1 -e BLOODWOOD_OFFSET="$OA" -e SECOND_OFFSET="$OB" \
        -v "$PWD/tests/interop:/t:ro" bloodwood-interop timeout 100 bash /t/linux-trust.sh "$1" || bad=1
}
sid() { $bw trust list --home "$1" | awk '/^this domain/ {print $5}'; }
expect() { local name=$1; shift; if "$@" > /dev/null 2>&1; then echo "ok    $name"; else echo "FAIL  $name"; bad=1; fi; }
no() { ! "$@"; }
add() { echo "$2" | $bw trust add "$3" --netbios "$4" --sid "$5" --home "$1"; }
SA=$(sid "$A") SB=$(sid "$B")
# In the container the second forest is at 127.0.0.2, so that is what its DNS should say.
$bw dns add wattle.example.test dc1 A 127.0.0.2 --home "$B" > /dev/null && $bw dns remove wattle.example.test dc1 A 127.0.0.1 --home "$B" > /dev/null
da=127.0.0.1:$((10053 + OA)) db=127.0.0.1:$((10053 + OB)) dead=127.0.0.1:9
{
    $bw dns forward wattle.example.test $db --home "$A" && $bw dns forward corp.example.test $da --home "$B"
    $bw dns forward spare.example.test $dead $db --home "$A" && $bw dns add-zone spare.example.test --home "$B" && $bw dns add spare.example.test a A 10.9.8.7 --home "$B"
    $bw dns forward dead.example.test $dead --home "$A"
    $bw dns forward loop.example.test $db --home "$A" && $bw dns forward loop.example.test $da --home "$B"
} > /dev/null || bad=1
stage before
expect "a short trust password is refused" no add "$A" short wattle.example.test WATTLE "$SB"
expect "a domain cannot trust itself" no add "$A" Two-Forest-Handshake corp.example.test CORP "$SA"
expect "the first forest adds the trust" add "$A" Two-Forest-Handshake wattle.example.test WATTLE "$SB"
expect "the second forest adds the trust" add "$B" Two-Forest-Handshake corp.example.test CORP "$SA"
expect "the trust is listed" sh -c "$bw trust list --home '$A' | grep -q 'wattle.example.test.*two-way'"
expect "trust passwords cannot be read" no sh -c "$bw search '(objectClass=trustedDomain)' trustAuthIncoming trustAuthOutgoing --home '$A' | grep -i 'trustAuth.*:'"
stage trusted
echo New-Handshake-Words-2 | $bw trust password wattle.example.test --home "$A"
stage half
echo New-Handshake-Words-2 | $bw trust password corp.example.test --home "$B"
stage rotated
$bw trust delete corp.example.test --home "$B"
stage removed
exit $bad
