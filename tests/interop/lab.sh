#!/bin/sh
# Create a fresh lab forest with test accounts and run the server on loopback.
# LAB_OFFSET moves every port up, so that several labs can run at once.
#   tests/interop/lab.sh start DIR   |   tests/interop/lab.sh stop DIR
set -eu
cd "$(dirname "$0")/../.."
bin=build/bloodwood
home=$2
domain=${LAB_DOMAIN:-corp.example.test}
export BLOODWOOD_HOME="$home"
. tests/interop/signal.sh
stop() { signal_lab "$home" && sleep 1; rm -f "$home.pid"; true; }
case "$1" in
start)
    stop
    # Only ever remove a folder this script made.
    if [ -e "$home" ]; then
        [ -f "$home/.interop-lab" ] || { echo "$home exists and is not a test lab" >&2; exit 1; }
        rm -rf "$home"
    fi
    echo 'Red-Gum-Sap-2027' | $bin init --domain "$domain" --netbios "${LAB_NETBIOS:-CORP}" --host dc1 --port-offset "${LAB_OFFSET:-0}" > /dev/null
    touch "$home/.interop-lab"
    sed -i.bak "s/^replicate_seconds.*/replicate_seconds = 1/" "$home/bloodwood.conf"
    # LAB_SETTINGS turns on switches that are off by default: "allow_netlogon=true other=value"
    for s in ${LAB_SETTINGS:-}; do sed -i.bak "s/^${s%%=*} = .*/${s%%=*} = ${s#*=}/" "$home/bloodwood.conf"; done
    # LAB_FILES is the most files and connections that the server may have open.
    [ -z "${LAB_FILES:-}" ] || ulimit -n "$LAB_FILES"
    # Whatever goes wrong from here on, do not leave the server behind.
    trap stop EXIT
    $bin serve --home "$home" > "$home/server.log" 2>&1 &
    echo $! > "$home.pid"
    for _ in $(seq 1 60); do [ -S "$home/ldapi" ] && break; kill -0 $! 2>/dev/null || break; sleep 0.2; done
    [ -S "$home/ldapi" ] || { echo "The server did not start:" >&2; tail -3 "$home/server.log" >&2; stop; exit 1; }
    {
        echo 'New-Gum-Leaf-99' | $bin user add ann --name 'Ann Lee'
        echo 'Blue-Gum-Leaf-88' | $bin user add bob --name 'Bob Tan'
        $bin group add staff
        $bin group add-member staff ann
        # A web front end that may pass users on to a file server, and accounts that must be refused.
        echo 'Front-Door-Lamp-71' | $bin user add web
        $bin spn add web HTTP/web.$domain
        echo 'Paper-Cabinet-Key-72' | $bin user add files
        $bin spn add files cifs/files.$domain
        $bin user flag web trusted-to-auth-for-delegation on
        $bin user set web msDS-AllowedToDelegateTo=cifs/files.$domain
        echo 'Snow-Gum-Bark-55' | $bin user add vip
        $bin group add-member 'Protected Users' vip
        echo 'New-Gum-Leaf-99' | $bin user add off
        $bin user disable off
        mkdir -p "tests/interop/work/${LAB_OFFSET:-0}"
        rm -f "tests/interop/work/${LAB_OFFSET:-0}/web.keytab"
        echo 'Front-Door-Lamp-71' | $bin keytab HTTP/web.$domain --account web --out "tests/interop/work/${LAB_OFFSET:-0}/web.keytab"
        # Browsers have to know who issued the server's certificate.
        cp "$home/tls/ca.pem" "tests/interop/work/${LAB_OFFSET:-0}/ca.pem"
        # Clients on this machine reach the server by address.
        $bin spn add 'DC1$' ldap/127.0.0.1
    } > /dev/null
    trap - EXIT
    ;;
stop) stop ;;
esac
