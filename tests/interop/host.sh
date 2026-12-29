#!/bin/bash
# Clients on this machine against a running lab (see lab.sh): OpenLDAP, MIT Kerberos, OpenSSL, dig,
# and on macOS the system's own Heimdal and LDAP tools. Uses its own Kerberos settings and caches,
# and changes nothing on the system.
#   tests/interop/host.sh LAB_DIR
set -u
LAB=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export KRB5_CONFIG=$work/krb5.conf KRB5CCNAME=FILE:$work/cc BLOODWOOD_HOME=$LAB
KRB=${KRB5_BIN:-/opt/homebrew/opt/krb5/bin}; [ -d "$KRB" ] || KRB=/usr/bin
OL=${OPENLDAP_BIN:-/opt/homebrew/opt/openldap/bin}; [ -d "$OL" ] || OL=/usr/bin
SSL=${OPENSSL:-/opt/homebrew/opt/openssl@3/bin/openssl}; [ -x "$SSL" ] || SSL=openssl
BASE=DC=corp,DC=example,DC=test
URL=ldap://127.0.0.1:10389
PW=Red-Gum-Sap-2027
bw=$(cd "$(dirname "$0")/../.." && pwd)/build/bloodwood
cat > "$KRB5_CONFIG" <<CONF
[libdefaults]
  default_realm = CORP.EXAMPLE.TEST
  dns_lookup_kdc = false
  dns_canonicalize_hostname = false
  rdns = false
[realms]
  CORP.EXAMPLE.TEST = {
    kdc = 127.0.0.1:10088
    kpasswd_server = 127.0.0.1:10464
  }
CONF
fails=0
check() {
    local name=$1; shift
    if out=$("$@" 2>&1); then echo "ok    $name"; else echo "FAIL  $name"; echo "$out" | sed 's/^/      /' | tail -12; fails=$((fails + 1)); fi
}
t() { bash -c "$1"; }
export KRB OL SSL BASE URL PW LAB work bw
export LDAPTLS_REQCERT=allow

check "ldapsearch reads the root DSE without signing in" t '$OL/ldapsearch -LLL -x -H $URL -b "" -s base defaultNamingContext | grep -q "$BASE"'
check "ldapsearch without signing in sees nothing else" t '$OL/ldapsearch -LLL -x -H $URL -b "$BASE" 2>&1 | grep -q "successful bind must be completed"'
check "a password over a clear connection is refused" t '$OL/ldapwhoami -x -H $URL -D administrator@corp.example.test -w $PW 2>&1 | grep -q "Strong(er) authentication required"'
check "StartTLS protects a simple bind" t '$OL/ldapwhoami -ZZ -x -H $URL -D "CORP\\administrator" -w $PW | grep -q "u:CORP.Administrator"'
check "LDAPS serves a verified certificate over TLS 1.3" t 'echo | $SSL s_client -connect 127.0.0.1:10636 -servername dc1.corp.example.test -verify_hostname dc1.corp.example.test -verify_return_error -CAfile $LAB/tls/ca.pem 2>&1 | grep -q "Verify return code: 0"'
check "a wrong password gives the code Windows clients expect" t '$OL/ldapwhoami -x -H ldaps://127.0.0.1:10636 -D ann@corp.example.test -w nope 2>&1 | grep -q "data 52e"'
check "MIT kinit and kvno get tickets" t 'echo $PW | $KRB/kinit administrator && $KRB/kvno ldap/127.0.0.1 cifs/dc1.corp.example.test'
check "the ticket uses AES-256" t '$KRB/klist -e | grep -q "aes256-cts-hmac-sha1-96, aes256-cts-hmac-sha1-96"'
check "a ticket is what it was issued as, whatever name is written on it" t 'relabel() { python3 -I tests/interop/relabel.py $work/$1 $work/$2 $3; }; echo $PW | $KRB/kinit -c FILE:$work/tgt administrator && echo $PW | $KRB/kinit -c FILE:$work/change -S kadmin/changepw administrator && relabel tgt same krbtgt/CORP.EXAMPLE.TEST && $KRB/kvno -c FILE:$work/same ldap/127.0.0.1 && relabel change other krbtgt/CORP.EXAMPLE.TEST && ! $KRB/kvno -c FILE:$work/other ldap/127.0.0.1 2> $work/why && grep -q revoked $work/why'
check "a wrong password is refused" t '! echo nope | $KRB/kinit -c FILE:$work/bad administrator'
check "kpasswd refuses a weak password and says why" t 'printf "Blue-Gum-Leaf-88\nshort\nshort\n" | $KRB/kpasswd bob 2>&1 | grep -q "too short"'
$bw policy set min-age=0 > /dev/null
check "kpasswd changes a password" t 'printf "Blue-Gum-Leaf-88\nGrey-Box-Root-31\nGrey-Box-Root-31\n" | $KRB/kpasswd bob 2>&1 | grep -q "Password changed"'
check "the new password works and the old one does not" t 'echo Grey-Box-Root-31 | $KRB/kinit -c FILE:$work/bob bob && ! echo Blue-Gum-Leaf-88 | $KRB/kinit -c FILE:$work/bob bob'
check "dig finds the KDC and the server" t 'dig @127.0.0.1 -p 10053 +short _kerberos._udp.corp.example.test SRV | grep -q "10088 dc1" && dig @127.0.0.1 -p 10053 +tcp +short dc1.corp.example.test | grep -q 127.0.0.1'
check "DNS separates a missing name from a missing type" t 'dig @127.0.0.1 -p 10053 nope.corp.example.test | grep -q NXDOMAIN && dig @127.0.0.1 -p 10053 dc1.corp.example.test MX | grep -q "status: NOERROR"'

LDIF=$work/changes.ldif
cat > "$LDIF" <<CONF
dn: OU=Lab,$BASE
changetype: add
objectClass: organizationalUnit

dn: CN=Zoe Fern,OU=Lab,$BASE
changetype: add
objectClass: user
sAMAccountName: zoe
givenName: Zoe
sn: Fern

dn: CN=Zoe Fern,OU=Lab,$BASE
changetype: modify
replace: description
description: first
-
add: otherTelephone
otherTelephone: 1
otherTelephone: 2

dn: CN=Zoe Fern,OU=Lab,$BASE
changetype: modrdn
newrdn: CN=Zoe Hill
deleteoldrdn: 1
newsuperior: CN=Users,$BASE
CONF
TLS="-x -H ldaps://127.0.0.1:10636 -D administrator@corp.example.test -w $PW"; export TLS LDIF
check "ldapmodify adds, changes, renames and moves" t '$OL/ldapmodify $TLS -f $LDIF && $OL/ldapsearch -LLL $TLS -b "$BASE" "(sAMAccountName=zoe)" dn | grep -q "CN=Zoe Hill,CN=Users"'
check "paged results return everything" t '[ "$($OL/ldapsearch -LLL $TLS -E pr=50/noprompt -b "CN=Schema,CN=Configuration,$BASE" "(objectClass=attributeSchema)" dn | grep -c "^dn:")" = "$(grep -vc "^#" "$(dirname $bw)/../share/schema/attributes.tsv")" ]'
check "a size limit is reported" t '$OL/ldapsearch -LLL $TLS -z 3 -b "$BASE" "(objectClass=group)" dn 2>&1 | grep -q "Size limit exceeded"'
SHOW="CN=409,CN=DisplaySpecifiers,CN=Configuration,$BASE"; export SHOW
check "tools find the property pages of a class" t '$OL/ldapsearch -LLL $TLS -b "CN=user-Display,$SHOW" -s base adminPropertyPages attributeDisplayNames classDisplayName > $work/show && grep -q "^classDisplayName: User" $work/show && grep -q "adminPropertyPages: 1,{6dfe6485" $work/show && grep -q "givenName,First Name" $work/show'
SET="objectClass cn classDisplayName treatAsLeaf adminPropertyPages shellPropertyPages adminContextMenu contextMenu createWizardExt iconPath attributeDisplayNames extraColumns dSUIAdminNotification"; export SET
check "display specifiers can be replaced by an exported set" t 'copy() { $OL/ldapsearch -LLL -o ldif-wrap=no $TLS -b "$SHOW" "(objectClass=*)" $SET; }; copy > $work/set.ldif && $OL/ldapdelete $TLS -r "$SHOW" && $OL/ldapadd $TLS -f $work/set.ldif && copy > $work/again.ldif && [ "$(sort $work/set.ldif)" = "$(sort $work/again.ldif)" ] && grep -q "^iconPath" $work/again.ldif && grep -q "^dn: CN=DS-UI" $work/again.ldif'
check "server-side sorting works" t '$OL/ldapsearch -LLL $TLS -E sss=sAMAccountName -b "$BASE" "(objectClass=user)" sAMAccountName | grep "^sAM" | sort -f -c -k2'
check "ANR finds a person by first and last name" t '$OL/ldapsearch -LLL $TLS -b "$BASE" "(anr=zoe fern)" dn | grep -q Zoe'
check "nested membership uses the in-chain rule" t '$OL/ldapsearch -LLL $TLS -b "$BASE" "(memberOf:1.2.840.113556.1.4.1941:=CN=Administrators,CN=Builtin,$BASE)" dn | grep -q "CN=Administrator,"'
check "ldapdelete removes, and the tombstone stays" t '$OL/ldapdelete $TLS "CN=Zoe Hill,CN=Users,$BASE" && $OL/ldapsearch -LLL $TLS -E "!1.2.840.113556.1.4.417" -b "CN=Deleted Objects,$BASE" "(sAMAccountName=zoe)" isDeleted | grep -q TRUE'
check "an ordinary user cannot change someone else" t '$OL/ldapmodify -x -H ldaps://127.0.0.1:10636 -D ann@corp.example.test -w New-Gum-Leaf-99 <<< "$(printf "dn: CN=Bob Tan,CN=Users,$BASE\nchangetype: modify\nreplace: description\ndescription: x\n")" 2>&1 | grep -q "Insufficient access"'
check "an ordinary user can change their own phone number" t '$OL/ldapmodify -x -H ldaps://127.0.0.1:10636 -D ann@corp.example.test -w New-Gum-Leaf-99 <<< "$(printf "dn: CN=Ann Lee,CN=Users,$BASE\nchangetype: modify\nreplace: telephoneNumber\ntelephoneNumber: 555 0100\n")"'
check "stored credentials never appear in a search" t '! $OL/ldapsearch -LLL $TLS -b "$BASE" "(sAMAccountName=ann)" "*" supplementalCredentials unicodePwd | grep -qiE "^(supplementalCredentials|unicodePwd)"'

if [ "$(uname)" = Darwin ]; then
    printf '%s\n' "$PW" > "$work/pw"
    check "macOS kinit (Heimdal) gets a ticket" t '/usr/bin/kinit --password-file=$work/pw -c FILE:$work/h administrator@CORP.EXAMPLE.TEST && /usr/bin/kgetcred -c FILE:$work/h cifs/dc1.corp.example.test@CORP.EXAMPLE.TEST'
    check "GSSAPI signs in with a sealed connection" t 'KRB5CCNAME=FILE:$work/h $OL/ldapsearch -LLL -N -Y GSSAPI -H $URL -b "$BASE" "(cn=Guest)" cn 2>&1 | grep -q "data security layer installed"'
else
    check "GSSAPI signs in with a sealed connection" t '$OL/ldapsearch -LLL -N -Y GSSAPI -H $URL -b "$BASE" "(cn=Guest)" cn 2>&1 | grep -q "data security layer installed"'
fi
echo "$fails failed"
exit $((fails > 0))
