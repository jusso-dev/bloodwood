#!/bin/bash
# The console against a lab server: a day of helpdesk jobs by clicks and key presses, a false
# server, a lost connection, a hostile name and an account with few rights. No window is opened.
#   tests/console/e2e.sh          build the lab and run the day
#   tests/console/e2e.sh many     the same window over ten thousand objects
# Loopback and high ports only.
set -u
cd "$(dirname "$0")/../.."
repo=$PWD
what=${1:-day}
offset=${LAB_OFFSET:-22000}
port=$((10636 + offset))
front=$((port + 1000))
[ -x build/bloodwood ] && [ -x build/bloodwood-e2e ] || {
    echo "build both first: blood build bloodwood.main -o build/bloodwood && blood build console.e2e.main -o build/bloodwood-e2e" >&2
    exit 2
}
# The program runs from a folder of its own on the system disk: macOS asks for permissions when a
# program on a removable disk reaches for the window system.
work=$(mktemp -d /tmp/bwc.XXXXXX) || exit 1
forwarder=
finish() {
    if [ -n "$forwarder" ]; then
        kill "$forwarder" 2>/dev/null
        wait "$forwarder" 2>/dev/null
    fi
    tests/console/lab.sh stop "$work/lab" 2>/dev/null
    case $work in /tmp/bwc.*) rm -rf "${work:?}" ;; esac
}
trap finish EXIT

if [ "$what" = many ]; then export BULK=10000; fi
LAB_OFFSET=$offset tests/console/lab.sh start "$work/lab" > "$work/lab.log" 2>&1 || { cat "$work/lab.log"; exit 1; }
# An object whose name is made to read backwards.
build/bloodwood group add "$(printf 'invoice\342\200\256gpj.exe')" --home "$work/lab" > /dev/null || exit 1
# A certificate authority that signed nothing of this server's.
build/bloodwood init --domain corp.example.test --home "$work/other" --port-offset 40000 > /dev/null 2>&1 <<< 'Red-Gum-Sap-2027' || exit 1

python3 -I tests/console/forward.py "$front" "$port" "$work" &
forwarder=$!
sleep 0.5

# Tickets from MIT Kerberos, for signing in without a password: one that gets others, and one file that
# holds the ticket for the directory already. The settings are for this run only.
KRB=${KRB5_BIN:-/opt/homebrew/opt/krb5/bin}; [ -d "$KRB" ] || KRB=/usr/bin
printf '[libdefaults]\n default_realm = CORP.EXAMPLE.TEST\n dns_lookup_kdc = false\n[realms]\n CORP.EXAMPLE.TEST = {\n  kdc = 127.0.0.1:%s\n }\n' $((10088 + offset)) > "$work/krb5.conf"
export KRB5_CONFIG=$work/krb5.conf
if [ "$what" = day ]; then
    for name in ticket ready; do echo 'Gum-Nut-Harbour-2027' | "$KRB/kinit" -c "FILE:$work/$name" morgan.reid > /dev/null || { echo "kinit failed" >&2; exit 1; }; done
    echo 'Gum-Nut-Harbour-2027' | "$KRB/kinit" -S ldap/dc1.corp.example.test -c "FILE:$work/only" morgan.reid > /dev/null || { echo "kinit -S failed" >&2; exit 1; }
    "$KRB/kvno" -q -c "FILE:$work/ready" ldap/dc1.corp.example.test || exit 1
    echo "not a ticket" > "$work/junk"
    # A pipe that nobody writes to would hold the window for ever.
    mkfifo "$work/pipe"
fi

cp build/bloodwood-e2e "$work/" || exit 1
cd "$work" || exit 1
timeout -k 5 240 ./bloodwood-e2e "$what" "$work/lab/tls/ca.pem" "$work/other/tls/ca.pem" "$front" "$work"
status=$?
cd "$repo" || exit 1
mkdir -p tests/interop/work/console
rm -f tests/interop/work/console/*.png
cp "$work"/*.png tests/interop/work/console/ 2>/dev/null
exit $status
