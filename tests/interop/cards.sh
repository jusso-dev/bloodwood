#!/bin/bash
# Sign-in with certificates: MIT Kerberos on this machine, with an authority made by OpenSSL.
#   tests/interop/cards.sh LAB OFFSET
set -u
export LAB=$1 OFFSET=$2
cd "$(dirname "$0")/../.." || exit 1
export bw=$PWD/build/bloodwood
OL=${OPENLDAP_BIN:-/opt/homebrew/opt/openldap/bin}; [ -d "$OL" ] || OL=/usr/bin
export OL LDAPTLS_REQCERT=allow
KRB=${KRB5_BIN:-/opt/homebrew/opt/krb5/bin}; [ -d "$KRB" ] || KRB=/usr/bin
SSL=${OPENSSL:-/opt/homebrew/opt/openssl@3/bin/openssl}; [ -x "$SSL" ] || SSL=openssl
work=$(mktemp -d); export KRB SSL work
[ -n "${KEEP:-}" ] && echo "files in $work" || trap 'rm -rf "$work"' EXIT
fails=0
check() {
    local name=$1; shift
    if out=$("$@" 2>&1); then echo "ok    $name"; else echo "FAIL  $name"; echo "$out" | sed 's/^/      /' | tail -14; fails=$((fails + 1)); fi
}
t() { bash -c "$1"; }

# A client that offers P-256 first, and one that offers the 2048-bit group. MIT's client also checks
# its own certificate, so it needs the card authorities as well.
for g in P-256 2048; do
    cat > "$work/$g.conf" <<E2
[libdefaults]
 default_realm = CORP.EXAMPLE.TEST
 dns_lookup_kdc = false
 pkinit_dh_min_bits = $g
 pkinit_anchors = FILE:$LAB/tls/ca.pem
 pkinit_anchors = FILE:$work/ca.pem
 pkinit_anchors = FILE:$work/twin.pem
 pkinit_anchors = FILE:$work/quiet.pem
[realms]
 CORP.EXAMPLE.TEST = {
  kdc = 127.0.0.1:$((10088 + OFFSET))
 }
E2
done
grep -v "$LAB/tls" "$work/P-256.conf" > "$work/stranger.conf"

cat > "$work/ssl.cnf" <<'E2'
[ca]
default_ca = d
[d]
default_md = sha256
[req]
distinguished_name = dn
[dn]
[authority]
basicConstraints = critical,CA:TRUE
keyUsage = critical,keyCertSign,cRLSign
subjectKeyIdentifier = hash
[quiet]
basicConstraints = critical,CA:TRUE
keyUsage = critical,keyCertSign
extendedKeyUsage = serverAuth
subjectKeyIdentifier = hash
[plain]
keyUsage = critical,digitalSignature
extendedKeyUsage = 1.3.6.1.4.1.311.20.2.2
subjectKeyIdentifier = hash
[server]
extendedKeyUsage = serverAuth
1.3.6.1.4.1.311.25.2 = ASN1:SEQUENCE:sid
[card]
keyUsage = critical,digitalSignature
extendedKeyUsage = clientAuth
subjectAltName = otherName:1.3.6.1.4.1.311.20.2.3;UTF8:$ENV::UPN
1.3.6.1.4.1.311.25.2 = ASN1:SEQUENCE:sid
[url]
keyUsage = critical,digitalSignature
extendedKeyUsage = 1.3.6.1.5.2.3.4
subjectAltName = @url_names
[url_names]
URI.1 = tag:microsoft.com\,2022-09-14:sid:$ENV::SID
[sid]
g = IMPLICIT:0,SEQUENCE:sid_name
[sid_name]
o = OID:1.3.6.1.4.1.311.25.2.1
v = EXPLICIT:0,FORMAT:ASCII,OCTETSTRING:$ENV::SID
E2
export UPN=nobody@corp.example.test SID=S-1-0-0
authority() { # name, subject, kind
    "$SSL" req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout "$work/$1.key" -out "$work/$1.pem" -days 30 -config "$work/ssl.cnf" -extensions "${3:-authority}" -subj "$2"
}
serial=100
# Issue a certificate: name, kind, key type, then more options for "openssl x509".
issue() {
    local name=$1 kind=$2 key=$3; shift 3
    serial=$((serial + 1))
    # shellcheck disable=SC2086
    "$SSL" req -newkey $key -nodes -keyout "$work/$name.key" -out "$work/$name.csr" -config "$work/ssl.cnf" -subj "/DC=test/DC=example/CN=$name" &&
    "$SSL" x509 -req -in "$work/$name.csr" -CA "$work/${BY:-ca}.pem" -CAkey "$work/${BY:-ca}.key" -set_serial $serial -days 5 -extfile "$work/ssl.cnf" -extensions "$kind" -out "$work/$name.pem" "$@"
}
sid_of() { $bw search "(sAMAccountName=$1)" objectSid --home "$LAB" | sed -n 's/^objectSid: //p'; }
EC="ec -pkeyopt ec_paramgen_curve:P-256"
{
    authority ca "/DC=test/DC=example/O=Wattle, Gum/CN=Card CA"
    # The same name with another key, and one that nobody trusts.
    authority twin "/DC=test/DC=example/O=Wattle, Gum/CN=Card CA"
    # One that may only issue certificates for servers, and may not sign revocation lists.
    authority quiet "/DC=test/DC=example/CN=Quiet CA" quiet
    ANN=$(sid_of ann) BOB=$(sid_of bob); export ANN BOB
    export UPN=ann@corp.example.test SID=$ANN
    issue ann card rsa:2048
    issue ann-ec card "$EC"
    issue ann-384 card "ec -pkeyopt ec_paramgen_curve:P-384"
    issue ann-url url "$EC"
    issue ann-lost card "$EC"
    issue ann-short card rsa:1024
    issue ann-web server "$EC"
    issue ann-old card "$EC" -not_before 20200101000000Z -not_after 20210101000000Z
    issue ann-ending card "$EC" -not_before 20200101000000Z -not_after "$(python3 -c 'import time; print(time.strftime("%Y%m%d%H%M%SZ", time.gmtime(time.time() + 1800)))')"
    issue ann-plain plain "$EC"
    UPN=dc1@corp.example.test SID=$(sid_of 'DC1$') issue machine card "$EC"
    BY=twin issue ann-twin card "$EC"
    BY=quiet issue ann-quiet card "$EC"
    UPN=bob@corp.example.test issue ann-as-bob card "$EC"
    UPN=ann@corp.example.test SID=$BOB issue bob-as-ann card "$EC"
    UPN=bob@corp.example.test SID=$BOB issue bob card "$EC"
} > "$work/made.log" 2>&1 || { cat "$work/made.log"; exit 1; }

# Sign in with a certificate: client settings, user, certificate, more options for kinit.
card() {
    local conf=$1 user=$2 name=$3; shift 3
    rm -f "$work/cc"
    KRB5_TRACE=$work/trace KRB5_CONFIG=$work/$conf.conf "$KRB/kinit" -c "FILE:$work/cc" -X "X509_user_identity=FILE:$work/$name.pem,$work/$name.key" "$@" "$user" < /dev/null
}
# A refused sign-in, and the error that the server gave: number, then the arguments of "card".
refused() {
    local code=$1 before; shift
    before=$(grep -c "refused with error $code" "$LAB/server.log")
    if card "$@"; then echo "it was let in"; return 1; fi
    # The server writes its log once it has answered.
    for _ in $(seq 1 30); do [ "$(grep -c "refused with error $code" "$LAB/server.log")" -gt "$before" ] && return 0; sleep 0.1; done
    echo "the server did not answer with error $code:"; tail -3 "$LAB/server.log"; return 1
}
password() { echo "$2" | KRB5_CONFIG=$work/P-256.conf "$KRB/kinit" -c "FILE:$work/${3:-pw}" "${@:4}" "$1"; }
revoke_list() { # days or seconds until it ends, then certificates
    local for=$1; shift
    : > "$work/index.txt"
    for c in "$@"; do "$SSL" ca -config "$work/ssl.cnf" -name d -revoke "$work/$c.pem" -keyfile "$work/ca.key" -cert "$work/ca.pem" || return 1; done
    # shellcheck disable=SC2086
    "$SSL" ca -config "$work/ssl.cnf" -name d -gencrl $for -keyfile "$work/ca.key" -cert "$work/ca.pem" -out "$work/ca.crl"
}
sed -i.bak "s|^default_md = sha256|&\ndatabase = $work/index.txt|" "$work/ssl.cnf"
: > "$work/index.txt"
admin() { $bw "$@" --home "$LAB"; }
export -f card refused password revoke_list admin

check "no certificate is taken before an authority is trusted" t '! card P-256 ann ann && ! grep -q "PKINIT" <(grep "Processing preauth" $work/trace)'
check "a certificate that is not an authority's cannot be trusted" t '! admin certificate trust $work/ann.pem'
check "an administrator trusts the card authority" t 'admin certificate trust $work/ca.pem && admin certificate list | grep -q "Card CA.*no revocation list"'
check "a certificate with the user's SID signs in, over P-256" t 'card P-256 ann ann && KRB5_CONFIG=$work/P-256.conf $KRB/klist -c FILE:$work/cc | grep -q "krbtgt/CORP.EXAMPLE.TEST"'
check "the client saw a KDC's certificate, a fresh key and a KDF" t 'cat $work/trace; grep -q "PKINIT used KDF 2B06010502030602" $work/trace && grep -q "PKINIT client matched KDC principal krbtgt/CORP.EXAMPLE.TEST@CORP.EXAMPLE.TEST" $work/trace && grep -q "received freshness token" $work/trace && grep -q "using P-256 key exchange" $work/trace'
check "the ticket works for a service" t 'KRB5_CONFIG=$work/P-256.conf $KRB/kvno -c FILE:$work/cc HTTP/web.corp.example.test'
check "over the 2048-bit group" t 'card 2048 ann ann && grep -q "using 2048-bit DH" $work/trace'
check "with keys on P-256 and P-384" t 'card P-256 ann ann-ec && card 2048 ann ann-384'
check "with the SID in a name of the certificate" t 'card P-256 ann ann-url'
check "a client that does not trust the server stops" t '! card stranger ann ann'
check "inside FAST armor" t 'password bob Blue-Gum-Leaf-88 armor && card P-256 ann ann -T FILE:$work/armor && card 2048 ann ann-ec -T FILE:$work/armor'
check "somebody else's certificate is refused" t 'refused 66 P-256 ann bob && refused 66 P-256 bob ann'
check "one with the wrong SID and the right name is refused" t 'refused 66 P-256 ann bob-as-ann && refused 75 P-256 ann ann-as-bob'
check "one with nothing but a name is refused" t 'refused 66 P-256 ann ann-plain'
check "until an administrator ties it to the account" t 'admin certificate map ann $work/ann-plain.pem && card P-256 ann ann-plain && refused 66 P-256 bob ann-plain && admin certificate unmap ann $work/ann-plain.pem && refused 66 P-256 ann ann-plain'
key_id=$("$SSL" x509 -in "$work/ann-plain.pem" -noout -ext subjectKeyIdentifier | tail -1 | tr -d ' :')
key_hash=$("$SSL" x509 -in "$work/ann-plain.pem" -pubkey -noout | "$SSL" pkey -pubin -outform DER | "$SSL" dgst -sha1 -r | cut -d' ' -f1)
export key_id key_hash
check "or ties its key, by identifier or hash, but not by names" t 'for m in "<SKI>$key_id" "<SHA1-PUKEY>$key_hash"; do admin user set ann "altSecurityIdentities=X509:$m" && card P-256 ann ann-plain || exit 1; done; for m in "<S>DC=test,DC=example,CN=ann-plain" "<I>DC=test,DC=example,O=\"Wattle, Gum\",CN=Card CA<S>DC=test,DC=example,CN=ann-plain"; do admin user set ann "altSecurityIdentities=X509:$m" && refused 66 P-256 ann ann-plain || exit 1; done; admin user set ann altSecurityIdentities='
check "a computer signs in with its own certificate" t 'card P-256 "dc1\$" machine && refused 66 P-256 "dc1\$" ann'
check "one from an authority with the same name and another key is refused" t 'refused 62 P-256 ann ann-twin'
check "one for another purpose is refused" t 'refused 77 P-256 ann ann-web'
check "an authority for servers only cannot vouch for people" t 'admin certificate trust $work/quiet.pem && refused 77 P-256 ann ann-quiet && $SSL ca -config $work/ssl.cnf -name d -gencrl -crldays 5 -keyfile $work/quiet.key -cert $work/quiet.pem -out $work/quiet.crl && ! admin certificate publish $work/quiet.crl; r=$?; admin certificate untrust $(admin certificate list | grep Quiet | cut -f1) && exit $r'
check "one with a short key is refused" t 'refused 71 P-256 ann ann-short'
check "requests that no proper client sends get the right error" python3 -I tests/interop/card_check.py $((10088 + OFFSET)) ann "$work" ann-ec ann-old ann-url
check "a ticket ends with its certificate" t 'card P-256 ann ann-ending -l 8h -r 3d && KRB5_CONFIG=$work/P-256.conf $KRB/klist -c FILE:$work/cc && python3 -I tests/interop/ticket_end.py $work/cc 1800'
check "a revocation list from somebody else cannot be published" t '$SSL ca -config $work/ssl.cnf -name d -gencrl -crldays 5 -keyfile $work/twin.key -cert $work/twin.pem -out $work/twin.crl && ! admin certificate publish $work/twin.crl'
check "a revoked certificate is refused and others still work" t 'revoke_list "-crldays 5" ann-lost && card P-256 ann ann-lost && admin certificate publish $work/ca.crl && cp $work/ca.crl $work/first.crl && refused 72 P-256 ann ann-lost && card P-256 ann ann && admin certificate list | grep -q "1 revoked, list good until"'
check "when the list runs out, nobody can tell, so nobody gets in" t 'revoke_list "-crlsec 4" && admin certificate publish $work/ca.crl && card P-256 ann ann && sleep 5 && refused 73 P-256 ann ann; r=$?; revoke_list "-crldays 5" && admin certificate publish $work/ca.crl && card P-256 ann ann && exit $r'
check "an older list cannot replace a newer one" t '! admin certificate publish $work/first.crl && card P-256 ann ann'
check "a list that nobody can read lets nobody in, and says so" t 'dn=$(admin search "(objectClass=cRLDistributionPoint)" cn --base CN=Configuration,DC=corp,DC=example,DC=test | sed -n "s/^dn: //p"); admin set "$dn" certificateRevocationList=nonsense && refused 73 P-256 ann ann && admin certificate list | grep -q "1 published revocation lists cannot be read"; r=$?; admin certificate publish $work/ca.crl && card P-256 ann ann && exit $r'
check "a certificate does not get to change the password" t 'refused 12 P-256 ann ann -S kadmin/changepw && password ann New-Gum-Leaf-99 change -S kadmin/changepw'
check "a password that has to be changed does not matter to a certificate" t 'admin user set ann pwdLastSet=0 && ! password ann New-Gum-Leaf-99 && card P-256 ann ann'
check "a disabled user is refused" t 'admin user disable ann && refused 18 P-256 ann ann; r=$?; admin user enable ann && exit $r'
check "an account that needs a card does not take its password" t 'admin user flag bob smartcard-required on && echo Blue-Gum-Leaf-89 | admin user password bob && ! password bob Blue-Gum-Leaf-89 && ! $OL/ldapwhoami -x -H ldaps://127.0.0.1:$((10636 + OFFSET)) -D bob@corp.example.test -w Blue-Gum-Leaf-89 && card P-256 bob bob'
check "a user without a certificate still signs in with a password" t 'password vip Snow-Gum-Bark-55'
check "an authority that is trusted no longer issues no sign-ins" t 'admin certificate untrust $(admin certificate list | cut -f1) && ! card P-256 bob bob && [ -z "$(admin certificate list)" ] && admin certificate trust $work/ca.pem && card P-256 bob bob'
echo
if [ "$fails" = 0 ]; then echo "All checks passed"; else echo "$fails checks failed"; exit 1; fi
