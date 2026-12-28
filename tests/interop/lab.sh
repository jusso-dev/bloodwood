#!/bin/sh
# Create a fresh lab forest with test accounts and run the server on loopback.
#   tests/interop/lab.sh start DIR   |   tests/interop/lab.sh stop DIR
set -eu
cd "$(dirname "$0")/../.."
bin=build/bloodwood
home=$2
export BLOODWOOD_HOME="$home"
stop() { [ -f "$home.pid" ] && kill "$(cat "$home.pid")" 2>/dev/null && sleep 1; rm -f "$home.pid"; true; }
case "$1" in
start)
    stop
    # Only ever remove a folder this script made.
    if [ -e "$home" ]; then
        [ -f "$home/.interop-lab" ] || { echo "$home exists and is not a test lab" >&2; exit 1; }
        rm -rf "$home"
    fi
    echo 'Red-Gum-Sap-2027' | $bin init --domain corp.example.test --netbios CORP --host dc1 > /dev/null
    touch "$home/.interop-lab"
    sed -i.bak "s/^replicate_seconds.*/replicate_seconds = 1/" "$home/bloodwood.conf"
    # LAB_SETTINGS turns on switches that are off by default: "allow_netlogon=true other=value"
    for s in ${LAB_SETTINGS:-}; do sed -i.bak "s/^${s%%=*} = .*/${s%%=*} = ${s#*=}/" "$home/bloodwood.conf"; done
    $bin serve > "$home/server.log" 2>&1 &
    echo $! > "$home.pid"
    for _ in 1 2 3 4 5 6 7 8 9 10; do [ -S "$home/ldapi" ] && break; sleep 0.3; done
    {
        echo 'New-Gum-Leaf-99' | $bin user add ann --name 'Ann Lee'
        echo 'Blue-Gum-Leaf-88' | $bin user add bob --name 'Bob Tan'
        $bin group add staff
        $bin group add-member staff ann
        # A web front end that may pass users on to a file server, and accounts that must be refused.
        echo 'Front-Door-Lamp-71' | $bin user add web
        $bin spn add web HTTP/web.corp.example.test
        echo 'Paper-Cabinet-Key-72' | $bin user add files
        $bin spn add files cifs/files.corp.example.test
        $bin user flag web trusted-to-auth-for-delegation on
        $bin user set web msDS-AllowedToDelegateTo=cifs/files.corp.example.test
        echo 'Snow-Gum-Bark-55' | $bin user add vip
        $bin group add-member 'Protected Users' vip
        echo 'New-Gum-Leaf-99' | $bin user add off
        $bin user disable off
        mkdir -p tests/interop/work
        rm -f tests/interop/work/web.keytab
        echo 'Front-Door-Lamp-71' | $bin keytab HTTP/web.corp.example.test --account web --out tests/interop/work/web.keytab
        # Clients on this machine reach the server by address.
        $bin spn add 'DC1$' ldap/127.0.0.1
    } > /dev/null
    ;;
stop) stop ;;
esac
