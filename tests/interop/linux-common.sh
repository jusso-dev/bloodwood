# Shared by the tests that run inside the client container.
#
# The server listens on high ports on the host. Forwarders inside this container put it on the
# standard ports, so the clients need no special settings.
set -u
HOST=${BLOODWOOD_HOST:-192.168.5.2}
DOMAIN=corp.example.test
REALM=CORP.EXAMPLE.TEST
PASSWORD=${BLOODWOOD_PASSWORD:-Red-Gum-Sap-2027}
fails=0

check() { # name, command...
    local name=$1; shift
    if out=$("$@" 2>&1); then echo "ok    $name"; else echo "FAIL  $name"; echo "$out" | sed 's/^/      /' | tail -15; fails=$((fails + 1)); fi
}

forward() { # standard port, server port, udp?
    socat "TCP4-LISTEN:$1,fork,reuseaddr" "TCP4:$HOST:$2" &
    [ "$1" = "$2" ] || true
    [ "${3:-}" = udp ] && socat -T5 "UDP4-LISTEN:$1,fork,reuseaddr" "UDP4:$HOST:$2" &
}
for p in "389 10389 udp" "10389 10389 udp" "636 10636" "3268 13268" "13268 13268" "88 10088 udp" "10088 10088 udp" "464 10464 udp" "10464 10464 udp" "53 10053 udp" "445 10445"; do
    # shellcheck disable=SC2086
    forward $p
done 2>/dev/null
sleep 1
echo "nameserver 127.0.0.1" > /etc/resolv.conf
hostname client1 2>/dev/null || true
echo "127.0.1.1 client1.$DOMAIN client1" >> /etc/hosts
cat > /etc/krb5.conf <<CONF
[libdefaults]
  default_realm = $REALM
  dns_lookup_kdc = true
  rdns = false
CONF


finish() {
    [ -n "${KEEP:-}" ] && exec bash
    echo "$fails failed"
    exit $((fails > 0))
}
