#!/bin/bash
# Password sign-in with SPAKE (RFC 9588), with MIT Kerberos on this machine.
#   tests/interop/spake.sh LAB OFFSET
# The lab has to run with encrypted_timestamps=false.
set -u
export LAB=$1 OFFSET=$2
cd "$(dirname "$0")/../.." || exit 1
export bw=$PWD/build/bloodwood
KRB=${KRB5_BIN:-/opt/homebrew/opt/krb5/bin}; [ -d "$KRB" ] || KRB=/usr/bin
work=$(mktemp -d); export KRB work
trap 'rm -rf "$work"' EXIT
fails=0
check() {
    local name=$1; shift
    if out=$("$@" 2>&1); then echo "ok    $name"; else echo "FAIL  $name"; echo "$out" | sed 's/^/      /' | tail -14; fails=$((fails + 1)); fi
}
t() { bash -c "$1"; }
conf() { # name, then lines for [libdefaults]
    local name=$1; shift
    { printf '[libdefaults]\n default_realm = CORP.EXAMPLE.TEST\n dns_lookup_kdc = false\n'; printf ' %s\n' "$@"
      printf '[realms]\n CORP.EXAMPLE.TEST = {\n  kdc = 127.0.0.1:%s\n  kpasswd_server = 127.0.0.1:%s\n }\n' $((10088 + OFFSET)) $((10464 + OFFSET)); } > "$work/$name.conf"
}
conf plain
conf p256 'spake_preauth_groups = P-256'
for e in aes128-cts-hmac-sha1-96 aes256-cts-hmac-sha384-192 aes128-cts-hmac-sha256-128; do conf $e "permitted_enctypes = $e"; done
sign() { # settings, user, password, more options for kinit
    local conf=$1 user=$2 word=$3; shift 3
    rm -f "$work/cc" "$work/trace"
    echo "$word" | KRB5_TRACE=$work/trace KRB5_CONFIG=$work/$conf.conf "$KRB/kinit" -c "FILE:$work/cc" "$@" "$user"
}
admin() { $bw "$@" --home "$LAB"; }
count() { admin search "(sAMAccountName=$1)" badPwdCount | sed -n 's/^badPwdCount: //p'; }
export -f sign admin count
check "MIT kinit signs in with SPAKE" t 'sign plain ann New-Gum-Leaf-99 && grep -q "SPAKE key generated" $work/trace && ! grep -q "Encrypted timestamp" $work/trace'
check "the ticket works for a service" t 'KRB5_CONFIG=$work/plain.conf $KRB/kvno -c FILE:$work/cc HTTP/web.corp.example.test'
for e in aes128-cts-hmac-sha1-96 aes256-cts-hmac-sha384-192 aes128-cts-hmac-sha256-128; do
    check "with $e" t "sign $e ann New-Gum-Leaf-99 && grep -q 'SPAKE key generated' \$work/trace"
done
check "a wrong password is refused and counted once" t 'n=$(count ann); ! sign plain ann wrong && [ "$(count ann)" = $((n + 1)) ]'
check "the right one clears the count" t 'sign plain ann New-Gum-Leaf-99 && [ "$(count ann)" = 0 ]'
check "a client without the group cannot sign in" t '! sign p256 ann New-Gum-Leaf-99 && grep -q "Preauthentication failed" $work/trace && ! grep -q "key generated" $work/trace'
# macOS has a client that knows timestamps only. The host suite shows that it works when they are allowed.
[ "$(uname)" = Darwin ] && check "an encrypted timestamp is not taken" t 'echo New-Gum-Leaf-99 > $work/pw; ! KRB5_CONFIG=$work/plain.conf /usr/bin/kinit --password-file=$work/pw -c FILE:$work/h ann@CORP.EXAMPLE.TEST'
check "a password that has to be changed can be, and nothing else" t 'admin user set ann pwdLastSet=0 && ! sign plain ann New-Gum-Leaf-99 && sign plain ann New-Gum-Leaf-99 -S kadmin/changepw && printf "New-Gum-Leaf-99\nTall-Tree-Moss-42\nTall-Tree-Moss-42\n" | KRB5_CONFIG=$work/plain.conf $KRB/kpasswd ann && sign plain ann Tall-Tree-Moss-42'
check "guessing locks the account" t 'admin policy set lockout-threshold=3 > /dev/null; for i in 1 2 3; do sign plain bob wrong-$i && exit 1; done; ! sign plain bob Blue-Gum-Leaf-88 2> $work/why; grep -qi revoked $work/why && admin user unlock bob && sign plain bob Blue-Gum-Leaf-88'
check "protected users sign in this way too" t 'sign plain vip Snow-Gum-Bark-55 && grep -q "SPAKE key generated" $work/trace'
echo "$fails failed"
exit $((fails > 0))
