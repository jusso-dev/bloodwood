#!/bin/bash
# Second opinions from the PDC emulator, with MIT Kerberos and OpenLDAP on this machine.
#   tests/interop/pdc.sh FIRST_LAB OFFSET SECOND_DIR SECOND_OFFSET
# FIRST_LAB is a running lab, which holds every role. The second server is made here, and asks for
# changes every ten minutes only, so that it lags behind when nobody tells it anything.
set -u
A=$1 OA=$2 B=$3 OB=$4
cd "$(dirname "$0")/../.." || exit 1
bw=$PWD/build/bloodwood
KRB=${KRB5_BIN:-/opt/homebrew/opt/krb5/bin}; [ -d "$KRB" ] || KRB=/usr/bin
OL=${OPENLDAP_BIN:-/opt/homebrew/opt/openldap/bin}; [ -d "$OL" ] || OL=/usr/bin
work=$(mktemp -d)
fails=0
check() {
    local name=$1; shift
    if out=$("$@" 2>&1); then echo "ok    $name"; else echo "FAIL  $name"; echo "$out" | sed 's/^/      /' | tail -12; fails=$((fails + 1)); fi
}
t() { bash -c "$1"; }
. tests/interop/signal.sh
stop() { signal_lab "$B"; rm -f "$B.pid"; }
trap 'stop; rm -rf "$work"' EXIT
if [ -e "$B" ]; then [ -f "$B/.interop-lab" ] || { echo "$B exists and is not a test lab" >&2; exit 1; }; rm -rf "$B"; fi
echo Red-Gum-Sap-2027 | $bw join --server dc1.corp.example.test --address "127.0.0.1:$((10636 + OA))" --ca "$A/tls/ca.pem" --host dc2 --port-offset "$OB" --home "$B" > /dev/null || exit 1
touch "$B/.interop-lab"
sed -i.bak "s/^replicate_seconds.*/replicate_seconds = 600/" "$B/bloodwood.conf"
$bw serve --home "$B" > "$B/server.log" 2>&1 &
echo $! > "$B.pid"
for _ in $(seq 1 40); do [ -S "$B/ldapi" ] && break; sleep 0.2; done
for x in "tcp 1" "udp 65000"; do
    # shellcheck disable=SC2086
    set -- $x
    printf '[libdefaults]\n default_realm = CORP.EXAMPLE.TEST\n dns_lookup_kdc = false\n udp_preference_limit = %s\n[realms]\n CORP.EXAMPLE.TEST = {\n  kdc = 127.0.0.1:%s\n }\n' "$2" $((10088 + OB)) > "$work/$1.conf"
done
export A B OA OB bw KRB OL work LDAPTLS_REQCERT=allow
sign() { echo "$2" | KRB5_CONFIG=$work/$1.conf "$KRB/kinit" -c "FILE:$work/cc" pip; }
bind() { "$OL/ldapwhoami" -x -H "ldaps://127.0.0.1:$((10636 + OB))" -D pip@corp.example.test -w "$1"; }
password() { echo "$1" | $bw user password pip --home "$A" > /dev/null; }
opinions() { grep -c "accepted a sign-in that failed here" "$B/server.log"; }
count() { $bw search '(sAMAccountName=pip)' badPwdCount --home "$1" | sed -n 's/^badPwdCount: //p'; }
# Give pip a new password on the first server and sign in with it on the second at once. Servers tell
# each other of such changes once a second, so a change right behind another one takes a moment. Try
# until the second server had to ask, and expect every try to work.
fresh() {
    local n before
    for n in 1 2 3 4 5 6 7 8; do
        before=$(opinions)
        echo "Tall-Tree-Moss-$1$n" | $bw user password quin --home "$A" > /dev/null
        password "Red-Fern-Leaf-$1$n"
        "${@:2}" "Red-Fern-Leaf-$1$n" || return 1
        sleep 0.3
        [ "$(opinions)" -gt "$before" ] && return 0
        sleep 1
    done
    echo "the second server never had to ask"; return 1
}
export -f sign bind password opinions count fresh
for u in pip quin; do echo Tall-Tree-Moss-42 | $bw user add $u --home "$A" > /dev/null; done
$bw policy set lockout-threshold=5 min-age=0 history=0 --home "$A" > /dev/null
soon() { for _ in $(seq 1 40); do bash -c "$1" > /dev/null 2>&1 && return 0; sleep 0.25; done; bash -c "$1"; }
export -f soon signal_lab
check "the second server knows the user" t 'soon "sign tcp Tall-Tree-Moss-42"'
check "a password that only the PDC emulator knows signs in elsewhere, with Kerberos over TCP" t 'fresh 1 sign tcp'
check "over UDP" t 'fresh 2 sign udp'
check "and with a simple bind" t 'fresh 3 bind'
check "after that the second server fetches the password for itself" t 'n=$(opinions); password Red-Fern-Leaf-91; soon "sign tcp Red-Fern-Leaf-91" && sleep 1.5 && m=$(opinions) && sign tcp Red-Fern-Leaf-91 && [ "$(opinions)" = "$m" ]'
check "a wrong password stays wrong, and counts once on each of them" t 'a=$(count $A) b=$(count $B); ! sign tcp wrong-one && [ $(count $A) = $((a + 1)) ] && [ $(count $B) = $((b + 1)) ] && ! bind wrong-one && [ $(count $A) = $((a + 2)) ] && [ $(count $B) = $((b + 2)) ]'
check "requests behind a doubtful bind wait for it" t 'python3 -I tests/interop/pipeline_check.py $((10636 + OB)) pip@corp.example.test wrong-one Red-Fern-Leaf-91'
check "two Kerberos requests on one connection both get an answer" t 'python3 -I tests/interop/guess_check.py pair $((10088 + OB)) pip'
locked() { $bw user show pip --home "$1" | grep -Eq '^ *locked +yes'; }
unlock() { $bw user unlock pip --home "$A" > /dev/null; soon "sign tcp Red-Fern-Leaf-91"; }
sign_first() { sed "s/:$((10088 + OB))/:$((10088 + OA))/" "$work/tcp.conf" > "$work/first.conf"; sign first "$1"; }
export -f locked unlock sign_first
unlock > /dev/null
check "guesses spread over both servers lock the account" t '! locked $A && for i in 1 2 3; do sign tcp wrong-$i; sign_first wrong-more-$i; done; locked $A && soon "locked $B" && ! sign tcp Red-Fern-Leaf-91 && unlock'
check "many guesses at once get no more tries than one after another" t 'sleep 1; python3 -I tests/interop/guess_check.py burst $((10636 + OB)) pip@corp.example.test 5 && soon "locked $B" && unlock'
# Here the second server has the news, and the PDC emulator is behind for a moment.
check "an old password never works again, whoever is behind" t 'old=Red-Fern-Leaf-91; for n in 1 2 3 4 5 6; do echo Blue-Moss-Leaf-$n | $bw user password quin --home $B > /dev/null; echo Grey-Moss-Leaf-$n | $bw user password pip --home $B > /dev/null; ! sign tcp $old && ! bind $old || { echo "try $n let the old one in"; exit 1; }; soon "sign_first Grey-Moss-Leaf-$n" && soon "sign tcp Grey-Moss-Leaf-$n" || exit 1; old=Grey-Moss-Leaf-$n; $bw user unlock pip --home $A > /dev/null; sleep 1.2; done; password Red-Fern-Leaf-91; unlock'
check "somebody who no longer has to change the password gets in" t 'for n in 1 2 3 4 5 6; do b=$(opinions); $bw user set pip pwdLastSet=0 --home $A > /dev/null; soon "! sign tcp Red-Fern-Leaf-91 < /dev/null" || exit 1; sleep 1.2; echo Tall-Tree-Fern-$n | $bw user password quin --home $A > /dev/null; $bw user set pip pwdLastSet=-1 --home $A > /dev/null; bind Red-Fern-Leaf-91 || exit 1; [ $(opinions) -gt $b ] && exit 0; sleep 1; done; exit 1'
check "the question follows the role to its holder" t '$bw roles take pdc --home $B && ! bind wrong-one && $bw roles take pdc --home $A && soon "$bw roles --home $B | grep -i pdc | grep -q CN=DC1," && unlock && sleep 1 && fresh 4 bind && password Red-Fern-Leaf-91 && unlock'
# Stopped, it takes connections and says nothing.
check "a silent PDC emulator costs one wait, not one for everybody" t 'signal_lab $A STOP; s=$SECONDS; ! bind wrong-one; first=$((SECONDS - s)); s=$SECONDS; ! bind wrong-two && ! sign tcp wrong-three && bind Red-Fern-Leaf-91; r=$?; rest=$((SECONDS - s)); signal_lab $A CONT; echo "$first s, then $rest s"; [ $r = 0 ] && [ $first -le 5 ] && [ $rest -le 2 ]'
signal_lab "$A" || { echo "FAIL  the first server is not running"; fails=$((fails + 1)); }; sleep 1
check "without the PDC emulator the second server answers for itself, and quickly" t 's=$SECONDS; ! sign tcp wrong-one && sign tcp Red-Fern-Leaf-91 && ! bind wrong-one && bind Red-Fern-Leaf-91; r=$?; echo "$((SECONDS - s)) s"; [ $r = 0 ] && [ $((SECONDS - s)) -le 5 ]'
echo "$fails failed"
exit $((fails > 0))
