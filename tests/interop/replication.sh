#!/bin/bash
# Two servers on this machine: the second joins the first, and both take changes.
#   tests/interop/replication.sh FIRST_LAB SECOND_DIR
# FIRST_LAB is a running lab from lab.sh. SECOND_DIR is made here.
set -u
A=$1; B=$2
cd "$(dirname "$0")/../.." || exit 1
bw=$PWD/build/bloodwood
work=$(mktemp -d)
KRB=${KRB5_BIN:-/opt/homebrew/opt/krb5/bin}; [ -d "$KRB" ] || KRB=/usr/bin
fails=0
check() {
    local name=$1; shift
    if out=$("$@" 2>&1); then echo "ok    $name"; else echo "FAIL  $name"; echo "$out" | sed 's/^/      /' | tail -12; fails=$((fails + 1)); fi
}
t() { bash -c "$1"; }
export A B bw work KRB
stop() { [ -f "$B.pid" ] && kill "$(cat "$B.pid")" 2>/dev/null; rm -f "$B.pid"; }
trap 'stop; rm -rf "$work"' EXIT
if [ -e "$B" ]; then [ -f "$B/.interop-lab" ] || { echo "$B exists and is not a test lab" >&2; exit 1; }; rm -rf "$B"; fi
start_second() {
    $bw serve --home "$B" >> "$B/server.log" 2>&1 &
    echo $! > "$B.pid"
    for _ in 1 2 3 4 5 6 7 8 9 10; do [ -S "$B/ldapi" ] && break; sleep 0.3; done
}
for n in 1 2; do
    cat > "$work/krb$n.conf" <<CONF
[libdefaults]
  default_realm = CORP.EXAMPLE.TEST
  dns_lookup_kdc = false
[realms]
  CORP.EXAMPLE.TEST = {
    kdc = 127.0.0.1:$((n * 1000 + 9088))
  }
CONF
done
# Wait until a command succeeds, for changes that travel.
soon() { for _ in $(seq 1 40); do bash -c "$1" >/dev/null 2>&1 && return 0; sleep 0.25; done; bash -c "$1"; }
export -f soon

check "a failed start leaves nothing in the way of the next" t '! echo weak | $bw init --domain retry.example.test --port-offset 3000 --home $work/retry && ! [ -e $work/retry ] && echo Red-Gum-Sap-2027 | $bw init --domain retry.example.test --port-offset 3000 --home $work/retry && ! echo x | $bw init --domain retry.example.test --home $work/retry && [ -d $work/retry/db ]'
check "two setups in one folder do not harm each other" t '( sleep 3; echo Red-Gum-Sap-2027 ) | $bw init --domain slow.example.test --port-offset 3000 --home $work/both > $work/slow 2>&1 & p=$!; echo Red-Gum-Sap-2027 | $bw init --domain quick.example.test --port-offset 3000 --home $work/both; ! wait $p && [ -d $work/both/db ] && [ -f $work/both/machine.secret ] && ! [ -e $work/both/setup.lock ] && grep -q "already has" $work/slow'
check "a wrong password cannot add a server" t '! echo wrong | $bw join --server dc1.corp.example.test --address 127.0.0.1:10636 --ca $A/tls/ca.pem --host dc9 --port-offset 3000 --home $work/bad'
check "an ordinary user cannot add a server" t '! echo New-Gum-Leaf-99 | $bw join --server dc1.corp.example.test --address 127.0.0.1:10636 --ca $A/tls/ca.pem --host dc9 --port-offset 3000 --home $work/bad2 --user ann'
check "the second server joins" t 'echo Red-Gum-Sap-2027 | $bw join --server dc1.corp.example.test --address 127.0.0.1:10636 --ca $A/tls/ca.pem --host dc2 --port-offset 1000 --home $B && touch $B/.interop-lab && sed -i.bak "s/^replicate_seconds.*/replicate_seconds = 1/" $B/bloodwood.conf'
start_second
check "it notes when it has every SYSVOL file" t 'soon "[ -f $B/sysvol.whole ]"'
check "it has the first server's users" t '$bw user list --home $B | grep -q ann'
check "a user signs in at the second server" t 'echo New-Gum-Leaf-99 | KRB5_CONFIG=$work/krb2.conf $KRB/kinit -c FILE:$work/c1 ann'
check "a ticket from the first server works at the second" t 'echo New-Gum-Leaf-99 | KRB5_CONFIG=$work/krb1.conf $KRB/kinit -c FILE:$work/c2 ann && KRB5_CONFIG=$work/krb2.conf $KRB/kvno -c FILE:$work/c2 ldap/dc2.corp.example.test'
check "a user made on the second appears on the first" t 'echo Tall-Tree-Moss-42 | $bw user add pip --home $B && soon "$bw user show pip --home $A"'
check "that user signs in at the first" t 'echo Tall-Tree-Moss-42 | KRB5_CONFIG=$work/krb1.conf $KRB/kinit -c FILE:$work/c3 pip'
check "a user made on the first appears on the second" t 'echo Tall-Tree-Moss-43 | $bw user add quin --home $A && soon "$bw user show quin --home $B"'
check "a group takes different members on each server" t '$bw group add crew --home $A && soon "$bw group show crew --home $B" && $bw group add-member crew pip --home $A && $bw group add-member crew quin --home $B && soon "[ \$($bw group show crew --home $A | grep -c member) = 2 ]" && soon "[ \$($bw group show crew --home $B | grep -c member) = 2 ]"'
check "a password change travels" t 'echo Tall-Tree-Moss-99 | $bw user password pip --home $A && soon "echo Tall-Tree-Moss-99 | KRB5_CONFIG=$work/krb2.conf $KRB/kinit -c FILE:$work/c4 pip"'
# From here on the servers pull every ten minutes, so only a message can bring a change at once.
sed -i.bak "s/^replicate_seconds.*/replicate_seconds = 600/" "$B/bloodwood.conf"
stop; sleep 1; start_second; sleep 2
check "a password change is passed on at once" t 'echo Tall-Tree-Moss-98 | $bw user password pip --home $A && soon "echo Tall-Tree-Moss-98 | KRB5_CONFIG=$work/krb2.conf $KRB/kinit -c FILE:$work/c4 pip"'
check "so is an account that is switched off" t '$bw user disable pip --home $A && soon "echo Tall-Tree-Moss-98 | KRB5_CONFIG=$work/krb2.conf $KRB/kinit -c FILE:$work/c4 pip 2>&1 | grep -qi revoked"'
check "and a lockout" t '$bw user enable pip --home $A && soon "echo Tall-Tree-Moss-98 | KRB5_CONFIG=$work/krb2.conf $KRB/kinit -c FILE:$work/c4 pip" && $bw policy set lockout-threshold=2 --home $A && for i in 1 2 3; do echo wrong | KRB5_CONFIG=$work/krb1.conf $KRB/kinit -c FILE:$work/c5 pip; done; soon "echo Tall-Tree-Moss-98 | KRB5_CONFIG=$work/krb2.conf $KRB/kinit -c FILE:$work/c4 pip 2>&1 | grep -qi revoked"; r=$?; $bw policy set lockout-threshold=0 --home $A; $bw user unlock pip --home $A; exit $r'
sleep 3 # The unlock is on its way as well, and brings everything up to then.
check "but an ordinary change waits" t '$bw user set pip description=later --home $A; sleep 2; ! $bw user show pip --home $B | grep -q later'
sed -i.bak "s/^replicate_seconds.*/replicate_seconds = 1/" "$B/bloodwood.conf"
stop; sleep 1; start_second
check "a deletion travels" t '$bw user delete quin --home $B && soon "! $bw user show quin --home $A"'
check "DNS on both servers lists both" t 'soon "[ \$(dig @127.0.0.1 -p 10053 +short _ldap._tcp.dc._msdcs.corp.example.test SRV | grep -c dc) = 2 ]" && [ "$(dig @127.0.0.1 -p 11053 +short _ldap._tcp.dc._msdcs.corp.example.test SRV | grep -c dc)" = 2 ]'
stop; sleep 1.5
check "changes made while the second is down arrive when it returns" t 'echo Tall-Tree-Moss-44 | $bw user add rae --home $A'
start_second
check "it catches up" t 'soon "$bw user show rae --home $B"'
check "a new policy's files reach the second server" t '$bw gpo add "Desk rules" --home $A > $work/gpo && id=$(sed "s/.*{/{/" $work/gpo) && soon "[ -f \"$B/sysvol/corp.example.test/Policies/$id/GPT.INI\" ]" && diff -r $A/sysvol $B/sysvol'
check "changed and deleted files follow" t 'S=$A/sysvol/corp.example.test/scripts; mkdir $S/tools && echo one > $S/tools/a.cmd && head -c 9000000 /dev/urandom > $S/big && soon "diff -r $A/sysvol $B/sysvol" && echo two > $S/tools/a.cmd && rm $S/big && soon "diff -r $A/sysvol $B/sysvol" && rm -r $S/tools && soon "diff -r $A/sysvol $B/sysvol"'
check "status names the partner" t '$bw repl --home $A | tee $work/status | grep -q dc2.corp.example.test'
sed 's/^/      /' "$work/status"
echo "$fails failed"
exit $((fails > 0))
