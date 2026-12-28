#!/bin/bash
# Ticket rules with MIT Kerberos, inside the client container: names, flags, lifetimes, account
# states and delegation.
cd "$(dirname "$0")" || exit 1
. ./linux-common.sh
B=DC=corp,DC=example,DC=test
export B PASSWORD DOMAIN REALM LDAPTLS_REQCERT=allow KT=/t/work/${BLOODWOOD_OFFSET:-0}
change() { ldapmodify -x -H ldaps://127.0.0.1 -D "administrator@$DOMAIN" -w "$PASSWORD" > /dev/null; }
# Replace one attribute of a user, or clear it.
put() { { printf 'dn: %s\nchangetype: modify\nreplace: %s\n' "$1" "$2"; [ -z "${3:-}" ] || printf '%s\n' "$2${3}"; } | change; }
quoted() { printf '"%s"' "$1" | iconv -t UTF-16LE | base64 -w0; }
ANN="CN=Ann Lee,CN=Users,$B"
in_as() { local u=$1 p=$2; shift 2; echo "$p" | kinit "$@" "$u" > /dev/null; }
as_ann() { in_as ann New-Gum-Leaf-99 "$@"; }
flags() { klist -f -c "$1" | grep -o 'Flags: [A-Za-z]*' | head -1 | cut -d' ' -f2; }
export -f change put in_as as_ann flags; export ANN
ldapadd -x -H ldaps://127.0.0.1 -D "administrator@$DOMAIN" -w "$PASSWORD" > /dev/null <<LDIF || fails=1
dn: CN=APP1,CN=Computers,$B
objectClass: computer
sAMAccountName: APP1\$
dNSHostName: app1.$DOMAIN
userAccountControl: 4096
unicodePwd:: $(quoted Granite-Peak-Rock-61)
servicePrincipalName: HOST/app1.$DOMAIN
servicePrincipalName: RestrictedKrbHost/app1.$DOMAIN

dn: CN=nospn,CN=Users,$B
objectClass: user
sAMAccountName: nospn
userPrincipalName: longer.name@$DOMAIN
userAccountControl: 512
unicodePwd:: $(quoted Granite-Peak-Rock-62)
LDIF
as_ann -c /tmp/ann

# Names
check "a service is found by its account name" kvno -c /tmp/ann 'APP1$'
check "and by a class that HOST stands for" kvno -c /tmp/ann "cifs/app1.$DOMAIN" "http/app1.$DOMAIN"
check "and by RestrictedKrbHost" kvno -c /tmp/ann "RestrictedKrbHost/app1.$DOMAIN"
check "names do not depend on case" bash -c 'in_as ANN New-Gum-Leaf-99 -c /tmp/x && kvno -c /tmp/x CIFS/APP1.corp.EXAMPLE.test'
check "an unknown service is refused as such" bash -c '! kvno -c /tmp/ann cifs/app9.$DOMAIN 2>/tmp/e; has -q "not found in Kerberos database" < /tmp/e'
check "an unknown user is refused as such" bash -c '! in_as nobody x 2>/tmp/e; has -q "not found in Kerberos database" < /tmp/e'
check "a client that asks for its proper name gets it" bash -c 'in_as longer.name@$DOMAIN Granite-Peak-Rock-62 -E -C -c /tmp/x && klist -c /tmp/x | has -q "Default principal: nospn@$REALM"'
check "a request to another realm is refused as such" bash -c 'printf "[libdefaults]\n default_realm = OTHER.TEST\n[realms]\n OTHER.TEST = {\n  kdc = 127.0.0.1\n }\n" > /tmp/other.conf; ! echo x | KRB5_CONFIG=/tmp/other.conf kinit ann 2>/tmp/e; has -qi "realm\|not found" < /tmp/e'

# Flags and lifetimes
check "a ticket can be forwarded when the client asks, and not else" bash -c 'as_ann -f -c /tmp/f && as_ann -F -c /tmp/g && flags /tmp/f | has -q F && ! flags /tmp/g | grep -q F'
check "and be made for a proxy" bash -c 'as_ann -p -c /tmp/x && flags /tmp/x | has -q P'
check "a ticket says that it is the first and that a password was checked" bash -c 'flags /tmp/f | has -q "I.*A\|A.*I"'
check "a lifetime can be shorter" bash -c 'as_ann -l 10m -c /tmp/x && s=$(klist -c /tmp/x | grep krbtgt) && a=$(date -d "$(echo $s | cut -d" " -f1,2)" +%s) b=$(date -d "$(echo $s | cut -d" " -f3,4)" +%s) && [ $((b - a)) -le 600 ]'
check "a longer one than allowed is cut short" bash -c 'as_ann -l 3d -c /tmp/x && s=$(klist -c /tmp/x | grep krbtgt) && a=$(date -d "$(echo $s | cut -d" " -f1,2)" +%s) b=$(date -d "$(echo $s | cut -d" " -f3,4)" +%s) && [ $((b - a)) -le 36001 ]'
check "a client that would take a longer one gets a ticket it can renew" bash -c 'as_ann -c /tmp/x && flags /tmp/x | has -q R && kinit -R -c /tmp/x'
check "a ticket that cannot be renewed is not" bash -c 'as_ann -l 10m -c /tmp/x && ! kinit -R -c /tmp/x 2>/tmp/e; has -qi "requested option\|renewable\|expired" < /tmp/e'
check "a ticket for later is refused" bash -c '! as_ann -s 1h -c /tmp/x 2>/tmp/e; has -qi "postdat\|requested option\|can.t fulfill" < /tmp/e'

# Transport
check "an answer too long for UDP is fetched over TCP" bash -c 'sed "s/^\[libdefaults\]/[libdefaults]\n udp_preference_limit = 65000/" /etc/krb5.conf > /tmp/udp.conf; rm -f /tmp/tr; KRB5_CONFIG=/tmp/udp.conf KRB5_TRACE=/tmp/tr as_ann -c /tmp/x && KRB5_CONFIG=/tmp/udp.conf KRB5_TRACE=/tmp/tr kvno -c /tmp/x cifs/app1.$DOMAIN && has -qi "response too big\|TCP" < /tmp/tr'

# Encryption types
E17=aes128-cts-hmac-sha1-96 E18=aes256-cts-hmac-sha1-96 E20=aes256-cts-hmac-sha384-192 E19=aes128-cts-hmac-sha256-128
export E17 E18 E19 E20
kind() { kdestroy -q -c /tmp/k 2>/dev/null; as_ann -c /tmp/k && kvno -c /tmp/k "cifs/app1.$DOMAIN" > /dev/null && klist -e -c /tmp/k | grep -A1 cifs/ | grep -o 'tkt): .*' | cut -d' ' -f2 | tr -d ,; }
export -f kind
check "a service's tickets use the types that its account lists" bash -c 'for p in 8:$E17 16:$E18 64:$E19 128:$E20 24:$E18; do put "CN=APP1,CN=Computers,$B" msDS-SupportedEncryptionTypes ": ${p%%:*}" && k=$(kind) && [ "$k" = "${p#*:}" ] || { echo "$p gave $k"; exit 1; }; done; put "CN=APP1,CN=Computers,$B" msDS-SupportedEncryptionTypes && [ "$(kind)" = $E18 ]'

# Account states
check "outside its logon hours an account is refused" bash -c 'put "$ANN" logonHours ":: $(head -c 21 /dev/zero | base64)" && ! as_ann -c /tmp/x 2>/tmp/e; r=$?; put "$ANN" logonHours; [ $r = 0 ] && has -qi "revoked" < /tmp/e && as_ann -c /tmp/x'
check "an account that has run out is refused" bash -c 'put "$ANN" accountExpires ": 133000000000000000" && ! as_ann -c /tmp/x 2>/tmp/e; r=$?; put "$ANN" accountExpires ": 0"; [ $r = 0 ] && has -qi "revoked\|expired" < /tmp/e && as_ann -c /tmp/x'
check "a password that must change is changed on the way in" bash -c 'put "CN=nospn,CN=Users,$B" pwdLastSet ": 0" && printf "Granite-Peak-Rock-62\nGranite-Peak-Rock-63\nGranite-Peak-Rock-63\n" | kinit -c /tmp/x nospn > /tmp/e 2>&1; has -qi "expired" < /tmp/e && in_as nospn Granite-Peak-Rock-63 -c /tmp/x'
check "an account without pre-authentication gets a ticket unasked" bash -c 'put "$ANN" userAccountControl ": 4194816" && rm -f /tmp/tr && KRB5_TRACE=/tmp/tr as_ann -c /tmp/x; r=$?; f=$(flags /tmp/x); put "$ANN" userAccountControl ": 512"; [ $r = 0 ] && ! grep -q "Additional pre-authentication required" /tmp/tr && case $f in *A*) exit 1;; esac'
check "a service that is switched off gets no tickets" bash -c 'put "CN=APP1,CN=Computers,$B" userAccountControl ": 4098" && as_ann -c /tmp/x && ! kvno -c /tmp/x cifs/app1.$DOMAIN 2>/tmp/e; r=$?; put "CN=APP1,CN=Computers,$B" userAccountControl ": 4096"; [ $r = 0 ]'
check "a user who is switched off gets no further tickets" bash -c 'as_ann -c /tmp/x && put "$ANN" userAccountControl ": 514" && ! kvno -c /tmp/x cifs/app1.$DOMAIN 2>/tmp/e; r=$?; put "$ANN" userAccountControl ": 512"; [ $r = 0 ] && has -qi "revoked" < /tmp/e'

# Delegation
check "a service trusted for delegation is marked as such" bash -c 'put "CN=APP1,CN=Computers,$B" userAccountControl ": 528384" && as_ann -f -c /tmp/x && kvno -c /tmp/x cifs/app1.$DOMAIN && klist -f -c /tmp/x | grep -A1 cifs/ | has -q "Flags: .*O"; r=$?; put "CN=APP1,CN=Computers,$B" userAccountControl ": 4096"; exit $r'
check "an account that may not be delegated gets no ticket to forward" bash -c 'put "$ANN" userAccountControl ": 1049088" && as_ann -f -c /tmp/x; f=$(flags /tmp/x); put "$ANN" userAccountControl ": 512"; case $f in *F*) exit 1;; esac'
check "user to user: a ticket for someone without a service, in their own session" bash -c 'in_as nospn Granite-Peak-Rock-63 -c /tmp/n && as_ann -c /tmp/x && kvno -c /tmp/x --u2u /tmp/n nospn@$REALM'
SID=$(ldapsearch -LLL -o ldif-wrap=no -x -H ldaps://127.0.0.1 -D "administrator@$DOMAIN" -w "$PASSWORD" -b "$B" '(sAMAccountName=web)' objectSid | sed -n 's/^objectSid:: //p'); export SID
allow() { python3 - "$1" <<'PY'
import base64, struct, sys
# An access control list that lets one SID act for others here.
sid = base64.b64decode(sys.argv[1])
ace = struct.pack("<BBHI", 0, 0, 8 + len(sid), 0x000F01FF) + sid
acl = struct.pack("<BBHHH", 2, 0, 8 + len(ace), 1, 0) + ace
owner = bytes([1, 2, 0, 0, 0, 0, 0, 5]) + struct.pack("<II", 32, 544)
print(base64.b64encode(struct.pack("<BBHIIII", 1, 0, 0x8004, 20, 0, 0, 20 + len(owner)) + owner + acl).decode())
PY
}
export -f allow
check "a service names who may act for users towards it" bash -c 'g() { kinit -k -t $KT/web.keytab -f -c /tmp/w HTTP/web.$DOMAIN && KRB5CCNAME=/tmp/w kvno -U ann -P cifs/app1.$DOMAIN; }; ! g 2>/dev/null && put "CN=APP1,CN=Computers,$B" msDS-AllowedToActOnBehalfOfOtherIdentity ":: $(allow $SID)" && g'
check "but not for someone who may not be delegated" bash -c 'g() { kinit -k -t $KT/web.keytab -f -c /tmp/w HTTP/web.$DOMAIN && KRB5CCNAME=/tmp/w kvno -U vip -P cifs/app1.$DOMAIN; }; ! g'
finish
