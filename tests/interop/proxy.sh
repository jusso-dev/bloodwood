#!/bin/bash
# Kerberos over HTTPS (MS-KKDCP), with MIT Kerberos on this machine.
#   tests/interop/proxy.sh LAB OFFSET
# The lab has to run with kdc_proxy=true. This gives it a certificate for "localhost".
set -u
export LAB=$1 OFFSET=$2
cd "$(dirname "$0")/../.." || exit 1
export bw=$PWD/build/bloodwood
KRB=${KRB5_BIN:-/opt/homebrew/opt/krb5/bin}; [ -d "$KRB" ] || KRB=/usr/bin
SSL=${OPENSSL:-/opt/homebrew/opt/openssl@3/bin/openssl}; [ -x "$SSL" ] || SSL=openssl
work=$(mktemp -d); export KRB SSL work
trap 'rm -rf "$work"' EXIT
fails=0
check() {
    local name=$1; shift
    if out=$("$@" 2>&1); then echo "ok    $name"; else echo "FAIL  $name"; echo "$out" | sed 's/^/      /' | tail -14; fails=$((fails + 1)); fi
}
t() { bash -c "$1"; }
. tests/interop/signal.sh
{
    ec="ec -pkeyopt ec_paramgen_curve:P-256"
    # shellcheck disable=SC2086
    "$SSL" req -x509 -newkey $ec -nodes -keyout "$work/ca.key" -out "$work/ca.pem" -days 5 -subj "/CN=Proxy test CA" -addext "keyUsage=critical,keyCertSign" &&
    "$SSL" req -newkey $ec -nodes -keyout "$work/server.key" -out "$work/server.csr" -subj "/CN=localhost" &&
    printf 'subjectAltName=DNS:localhost,DNS:dc1.corp.example.test\nextendedKeyUsage=serverAuth\n' > "$work/ext" &&
    "$SSL" x509 -req -in "$work/server.csr" -CA "$work/ca.pem" -CAkey "$work/ca.key" -days 5 -extfile "$work/ext" -out "$work/server.pem"
} > "$work/made.log" 2>&1 || { cat "$work/made.log"; exit 1; }
signal_lab "$LAB"; sleep 1
cp "$work/server.key" "$LAB/tls/server.key"; cat "$work/server.pem" "$work/ca.pem" > "$LAB/tls/server.pem"
# As few open files as macOS gives a program, so that a crowd can reach the limit.
ulimit -n 256
$bw serve --home "$LAB" >> "$LAB/server.log" 2>&1 &
echo $! > "$LAB.pid"
for _ in $(seq 1 40); do [ -S "$LAB/ldapi" ] && break; sleep 0.2; done

export PORT=$((10443 + OFFSET))
conf() { # name, authority, path
    printf '[libdefaults]\n default_realm = CORP.EXAMPLE.TEST\n dns_lookup_kdc = false\n[realms]\n CORP.EXAMPLE.TEST = {\n  kdc = https://localhost:%s%s\n  kpasswd_server = https://localhost:%s%s\n  http_anchors = FILE:%s\n }\n' "$PORT" "$3" "$PORT" "$3" "$2" > "$work/$1.conf"
}
conf good "$work/ca.pem" /KdcProxy
conf stranger "$LAB/tls/ca.pem" /KdcProxy
conf elsewhere "$work/ca.pem" /Other
sign() { # settings, user, password
    rm -f "$work/cc" "$work/trace"
    echo "$3" | KRB5_TRACE=$work/trace KRB5_CONFIG=$work/$1.conf "$KRB/kinit" -c "FILE:$work/cc" "$2"
}
export -f sign
check "MIT kinit signs in over HTTPS" t 'sign good ann New-Gum-Leaf-99 && cat $work/trace && grep -q "HTTPS request" $work/trace && ! grep -qi "UDP\|TCP request\|stream" $work/trace'
check "with SPAKE inside" grep -q "SPAKE key generated" "$work/trace"
check "and gets a ticket for a service" t 'KRB5_CONFIG=$work/good.conf $KRB/kvno -c FILE:$work/cc HTTP/web.corp.example.test'
check "a wrong password is refused" t '! sign good ann wrong && grep -q "Preauthentication failed" $work/trace'
check "a password can be changed" t 'printf "New-Gum-Leaf-99\nTall-Tree-Moss-42\nTall-Tree-Moss-42\n" | KRB5_CONFIG=$work/good.conf $KRB/kpasswd ann; $bw policy set min-age=0 --home $LAB > /dev/null; printf "New-Gum-Leaf-99\nTall-Tree-Moss-42\nTall-Tree-Moss-42\n" | KRB5_CONFIG=$work/good.conf $KRB/kpasswd ann; sign good ann Tall-Tree-Moss-42'
check "a client that does not trust the certificate sends nothing" t '! sign stranger ann Tall-Tree-Moss-42; cat $work/trace; grep -qi "certificate" $work/trace && ! grep -q "Received answer" $work/trace'
check "another path leads nowhere" t '! sign elsewhere ann Tall-Tree-Moss-42; cat $work/trace; grep -q "HTTPS request" $work/trace && ! grep -q "Received error from KDC" $work/trace'
check "requests that no proper client sends are refused, and the rest are served meanwhile" python3 -I tests/interop/proxy_check.py "$PORT" "$work/ca.pem"
check "a crowd outside does not keep LDAP clients out" python3 -I tests/interop/proxy_check.py "$PORT" "$work/ca.pem" $((10636 + OFFSET))
check "the server is well after that" t 'sign good ann Tall-Tree-Moss-42'
echo "$fails failed"
exit $((fails > 0))
