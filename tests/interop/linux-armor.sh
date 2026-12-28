#!/bin/bash
# Kerberos armoring (FAST) with MIT Kerberos, inside the client container. The server's settings
# say `kerberos_armoring = required`.
cd "$(dirname "$0")" || exit 1
. ./linux-common.sh
B=DC=corp,DC=example,DC=test
export B PASSWORD LDAPTLS_REQCERT=allow
quoted() { printf '"%s"' "$1" | iconv -t UTF-16LE | base64 -w0; }
ldapadd -x -H ldaps://127.0.0.1 -D "administrator@$DOMAIN" -w "$PASSWORD" > /dev/null <<LDIF || fails=1
dn: CN=PC7,CN=Computers,$B
objectClass: computer
sAMAccountName: PC7\$
userAccountControl: 4096
unicodePwd:: $(quoted Granite-Peak-Rock-61)
LDIF
# Sign in as someone and keep the client's own account of it.
sign() { # user, password, options...
    local u=$1 p=$2; shift 2
    rm -f /tmp/trace; echo "$p" | KRB5_TRACE=/tmp/trace kinit "$@" "$u"
}
export -f sign
check "a computer signs in without armor, having no ticket yet" sign 'PC7$' Granite-Peak-Rock-61 -c /tmp/armor
check "and learns from the protected part of the reply that armor is on offer" bash -c 'has -q "FAST negotiation: available" < /tmp/trace'
check "a user without armor is refused" bash -c '! sign ann New-Gum-Leaf-99 -c /tmp/plain 2>/tmp/e; has -qi "policy" < /tmp/e'
check "in the computer's armor the user signs in" sign ann New-Gum-Leaf-99 -c /tmp/ann -T /tmp/armor
check "the client says that armor and the encrypted challenge were used" bash -c 'has -q "FAST armor key" < /tmp/trace && has -qi "encrypted_challenge\|Encrypted challenge" < /tmp/trace && ! grep -qi "ENC-TIMESTAMP (2) *$\|Produced preauth for next request:.*PA-ENC-TIMESTAMP" /tmp/trace'
check "a wrong password in armor is refused, and says so" bash -c '! sign ann wrong-one -c /tmp/x -T /tmp/armor 2>/tmp/e; has -qi "password incorrect\|preauthentication failed" < /tmp/e && has -q "FAST" < /tmp/trace'
threshold() { printf 'dn: %s\nchangetype: modify\nreplace: lockoutThreshold\nlockoutThreshold: %s\n' "$B" "$1" | ldapmodify -x -H ldaps://127.0.0.1 -D "administrator@$DOMAIN" -w "$PASSWORD" > /dev/null; }
export -f threshold; export DOMAIN
check "wrong passwords in armor lock the account" bash -c 'threshold 2; for i in 1 2; do sign web wrong-one -c /tmp/x -T /tmp/armor; done; threshold 0; ! sign web Front-Door-Lamp-71 -c /tmp/x -T /tmp/armor 2>/tmp/e; has -qi "revoked" < /tmp/e'
check "so is a name that does not exist" bash -c '! sign nobody wrong-one -c /tmp/x -T /tmp/armor 2>/tmp/e; has -qi "not found" < /tmp/e'
check "a disabled account is refused in armor" bash -c '! sign off New-Gum-Leaf-99 -c /tmp/x -T /tmp/armor 2>/tmp/e; has -qi "revoked" < /tmp/e'
check "service tickets are asked for in armor too" bash -c 'rm -f /tmp/trace; KRB5_TRACE=/tmp/trace kvno -c /tmp/ann ldap/dc1.corp.example.test && has -q "FAST" < /tmp/trace && has -qi "Decoding FAST response" < /tmp/trace'
check "an unknown service is refused in armor" bash -c '! kvno -c /tmp/ann nfs/nowhere.corp.example.test 2>/tmp/e; has -qi "not found in Kerberos database" < /tmp/e'
check "the ticket works for LDAP" bash -c 'KRB5CCNAME=/tmp/ann ldapwhoami -N -Q -Y GSSAPI -H ldap://dc1.corp.example.test | has -qi "ann"'
check "one user's ticket is armor for another" sign bob Blue-Gum-Leaf-88 -c /tmp/bob -T /tmp/ann
finish
