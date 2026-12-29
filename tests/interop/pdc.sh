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
stop() { signal_lab "$B"; rm -f "$B.pid"; signal_lab "$B-c"; rm -f "$B-c.pid"; }
# A server that was stopped for a test must not stay so.
trap 'signal_lab "$A" CONT; stop; rm -rf "$work"' EXIT
serve() {
    $bw serve --home "$1" >> "$1/server.log" 2>&1 &
    echo $! > "$1.pid"
    for _ in $(seq 1 40); do [ -S "$1/ldapi" ] && break; sleep 0.2; done
}
# A server that asks for changes every ten minutes only: name, folder, offset.
add_server() {
    if [ -e "$2" ]; then [ -f "$2/.interop-lab" ] || { echo "$2 exists and is not a test lab" >&2; exit 1; }; rm -rf "$2"; fi
    echo Red-Gum-Sap-2027 | $bw join --server dc1.corp.example.test --address "127.0.0.1:$((10636 + OA))" --ca "$A/tls/ca.pem" --host "$1" --port-offset "$3" --home "$2" > /dev/null || exit 1
    touch "$2/.interop-lab"
    sed -i.bak "s/^replicate_seconds.*/replicate_seconds = 600/; s/^kdc_proxy.*/kdc_proxy = true/" "$2/bloodwood.conf"
    serve "$2"
}
add_server dc2 "$B" "$OB"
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
check "over HTTPS it waits for the same answer, and counts the same" t 'a=$(count $A) b=$(count $B); python3 -I tests/interop/guess_check.py https $((10443 + OB)) pip "$B/tls/ca.pem" dc2.corp.example.test && echo "$a to $(count $A), $b to $(count $B)" && [ $(count $A) = $((a + 1)) ] && [ $(count $B) = $((b + 1)) ]'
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
# Make the PDC emulator fall behind for certain: the second server gives a false address, and the first
# one forgets the address that it noted down when the second one joined. Questions still get through.
restart() { signal_lab "$1"; sleep 1.2; serve "$1"; }
apart() {
    echo "replication_address = 127.0.0.1:9" >> "$B/bloodwood.conf"; restart "$B"
    soon '$bw repl --home $A | grep -q 127.0.0.1:9' || return 1
    mkdir "$work/partners"; mv "$A"/partners/*.partner "$work/partners/"; restart "$A"
}
together() {
    sed -i.bak '/^replication_address = 127.0.0.1:9$/d' "$B/bloodwood.conf"; mv "$work"/partners/*.partner "$A/partners/"
    restart "$A"; restart "$B"
}
export -f restart serve apart together
old_passwords() {
    local r=0
    apart || return 1
    echo Grey-Moss-Leaf-55 | $bw user password pip --home "$B" > /dev/null; sleep 2
    sign_first Red-Fern-Leaf-91 || { echo "the PDC emulator is not behind"; r=1; }
    for touched in no yes; do
        # An administrator touches the account over there, which must not make its old password newer.
        [ $touched = no ] || $bw user set pip pwdLastSet=-1 --home "$A" > /dev/null
        if sign tcp Red-Fern-Leaf-91 || sign udp Red-Fern-Leaf-91 || bind Red-Fern-Leaf-91; then echo "the old one got in, touched: $touched"; r=1; fi
        sign tcp Grey-Moss-Leaf-55 && bind Grey-Moss-Leaf-55 || { echo "the new one did not, touched: $touched"; r=1; }
    done
    sign_first Red-Fern-Leaf-91 || { echo "the PDC emulator caught up too soon"; r=1; }
    together
    soon "sign_first Grey-Moss-Leaf-55" || { echo "the servers did not come together again"; r=1; }
    password Red-Fern-Leaf-91; unlock || r=1
    return $r
}
export -f old_passwords
check "an old password never works again, however far behind the PDC emulator is" old_passwords
check "after an unlock elsewhere the count starts again" t 'for i in 1 2 3 4 5; do sign tcp wrong-$i; done; soon "locked $B" && $bw user unlock pip --home $A > /dev/null && soon "! locked $B" && ! sign tcp wrong-6 && ! locked $B && sign tcp Red-Fern-Leaf-91'
check "somebody who no longer has to change the password gets in" t 'for n in 1 2 3 4 5 6; do b=$(opinions); $bw user set pip pwdLastSet=0 --home $A > /dev/null; soon "! sign tcp Red-Fern-Leaf-91 < /dev/null" || exit 1; sleep 1.2; echo Tall-Tree-Fern-$n | $bw user password quin --home $A > /dev/null; $bw user set pip pwdLastSet=-1 --home $A > /dev/null; bind Red-Fern-Leaf-91 || exit 1; [ $(opinions) -gt $b ] && exit 0; sleep 1; done; exit 1'
add_server dc3 "$B-c" $((OB + 250))
# The role moves only once the third server has a copy of all policy files.
check "the question goes to a new holder of the role, and no longer to the old one" t 'C=$B-c; soon "sign tcp Red-Fern-Leaf-91" && ! bind wrong-one && soon "$bw roles take pdc --home $C" && echo Blue-Moss-Leaf-20 | $bw user password quin --home $C > /dev/null && soon "$bw roles --home $B | grep -i pdc | grep -q CN=DC3," && soon "$bw user show pip --home $C" && a=$(count $A) c=$(count $C) && sleep 1.5 && ! bind wrong-two && echo "first $a to $(count $A), third $c to $(count $C)" && [ $(count $A) = $a ] && [ $(count $C) = $((c + 1)) ] && $bw roles take pdc --home $A && echo Blue-Moss-Leaf-21 | $bw user password quin --home $A > /dev/null && soon "$bw roles --home $B | grep -i pdc | grep -q CN=DC1," && unlock'
signal_lab "$B-c"; rm -f "$B-c.pid"
# Stopped, it takes connections and says nothing.
# How often the second server waited for nothing. Times say little on a busy machine.
silences() { grep -c "the PDC emulator does not answer" "$B/server.log"; }
export -f silences
check "a right password that has to be changed counts nothing, anywhere" t 'unlock; $bw user set pip pwdLastSet=0 --home $A > /dev/null; soon "! sign tcp Red-Fern-Leaf-91 < /dev/null" || exit 1; sleep 1; a=$(count $A) b=$(count $B); for i in 1 2 3; do sign tcp Red-Fern-Leaf-91 < /dev/null && exit 1; done; echo "$a to $(count $A), $b to $(count $B)"; [ "$(count $A)" = "$a" ] && [ "$(count $B)" = "$b" ]; r=$?; $bw user set pip pwdLastSet=-1 --home $A > /dev/null; soon "sign tcp Red-Fern-Leaf-91" && exit $r'
# The PDC emulator takes a second and a half to answer. A bind with a password that only it knows waits for
# that, whatever a stranger asks in the meantime. Try until the second server had to ask.
slow_answer() {
    local n b r
    for n in 1 2 3 4 5 6 7 8; do
        b=$(opinions)
        echo "Tall-Tree-Reed-$n" | $bw user password quin --home "$A" > /dev/null
        # The second server sleeps while the password changes, so it cannot have heard of it, however busy the machine is.
        signal_lab "$B" STOP || return 1
        password "Red-Fern-Reed-$n"; signal_lab "$A" STOP; r=$?; signal_lab "$B" CONT; [ $r = 0 ] || return 1
        bind "Red-Fern-Reed-$n" & local waiting=$!
        sleep 0.3; python3 -I tests/interop/guess_check.py offer $((10088 + OB)) quin; sleep 1.2
        signal_lab "$A" CONT; wait $waiting; r=$?
        [ $r = 0 ] || return 1
        sleep 0.3; [ "$(opinions)" -gt "$b" ] && return 0
        sleep 1
    done
    echo "the second server never had to ask"; return 1
}
export -f slow_answer
check "a stranger's offer does not cut short what others wait for" t 'slow_answer; r=$?; password Red-Fern-Leaf-91; soon "sign tcp Red-Fern-Leaf-91" && exit $r'
check "a silent PDC emulator costs one wait, not one for everybody" t 'unlock; sleep 1; bind wrong-one; n=$(silences); signal_lab $A STOP || exit 1; s=$SECONDS; bind wrong-two; first=$((SECONDS - s)); ! bind wrong-three && ! sign tcp wrong-four && bind Red-Fern-Leaf-91; r=$?; m=$(silences); signal_lab $A CONT; sleep 1; unlock; echo "$first s for the first, $((m - n)) waits in all"; [ $r = 0 ] && [ $first -ge 2 ] && [ $((m - n)) = 1 ]'
check "one request sent three times is one attempt with three answers" t 'sleep 1; unlock; a=$(count $B); sleep 30; bind wrong-one; signal_lab $A STOP || exit 1; python3 -I tests/interop/guess_check.py repeat $((10088 + OB)) pip; r=$?; signal_lab $A CONT; sleep 1; echo "from $a to $(count $B)"; [ $r = 0 ] && [ $(count $B) = $((a + 2)) ]; r=$?; unlock; exit $r'
check "of many that wait for one answer, none is left hanging" t 'sleep 30; unlock; bind wrong-one; signal_lab $A STOP || exit 1; python3 -I tests/interop/guess_check.py many $((10088 + OB)) pip; r=$?; signal_lab $A CONT; sleep 1; unlock; exit $r'
# A new start forgets that the PDC emulator was silent, so the second server does try to reach it.
signal_lab "$A" || { echo "FAIL  the first server is not running"; fails=$((fails + 1)); }
signal_lab "$B"; sleep 1.2; serve "$B"
check "without the PDC emulator the second server answers for itself, and quickly" t 's=$SECONDS; ! sign tcp wrong-one && sign tcp Red-Fern-Leaf-91 && ! bind wrong-one && bind Red-Fern-Leaf-91; r=$?; echo "$((SECONDS - s)) s"; [ $r = 0 ] && [ $((SECONDS - s)) -le 5 ]'
echo "$fails failed"
exit $((fails > 0))
