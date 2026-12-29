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
$bw user set ann mail=ann@corp.example.test > /dev/null || fails=$((fails + 1))
name=bloodwood-openid-$$
( sleep "${SUITE_LIMIT:-120}" & s=$!; trap 'kill $s; exit' TERM; wait $s; $docker rm -f "$name" ) > /dev/null 2>&1 &
guard=$!
$docker run --rm --tmpfs /tmp:exec --shm-size=1g --name "$name" --hostname client1 -e BLOODWOOD_OFFSET="$OFFSET" -v "$PWD/tests/interop:/t:ro" bloodwood-browsers bash /t/linux-openid.sh || fails=$((fails + 1))
{ kill $guard; wait $guard; } 2>/dev/null
check "the server says who signed in where, and who was turned away" t 'grep -q "'"'ann' signed in to the application 'vault'"'" $LAB/server.log && grep -q "'"'bob' may not use the application 'vault'"'" $LAB/server.log'
check "an application is deleted" t '$bw app delete vault && ! $bw app list | grep -q vault'
echo "$fails failed"
exit $((fails > 0))
