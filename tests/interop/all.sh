#!/bin/bash
# Run every client suite, each against its own lab, JOBS of them (3) at a time.
#   tests/interop/all.sh [SUITE...]     SUITE: host smb rpc join kerberos winbind channel policy web trust roles ldap changes armor tickets directory pdc cards spake proxy passkeys openid takeover
# DOCKER names the docker command, such as "docker --context colima".
set -u
cd "$(dirname "$0")/../.." || exit 1
[ -x build/bloodwood ] || { echo "build/bloodwood is missing. Build it first" >&2; exit 1; }
docker=${DOCKER:-docker}
root=${LAB_ROOT:-$(mktemp -d)}
mkdir -p "$root"
suites=${*:-host smb rpc join kerberos winbind channel policy web trust roles ldap changes armor tickets directory pdc cards spake proxy passkeys openid takeover}
run() { # suite, offset
    local lab=$root/lab-$1 settings=
    local script=$1 extra=
    case $1 in
        winbind | policy) settings=allow_netlogon=true ;;
        # The same client, with its secure channel resting on Kerberos and the older one switched off.
        armor) settings=kerberos_armoring=required ;;
        proxy) settings=kdc_proxy=true ;;
        passkeys) settings=passkeys=true ;;
        openid | takeover) settings="passkeys=true openid=true" ;;
        # adcli and SSSD get by without encrypted timestamps too.
        spake | join) settings=encrypted_timestamps=false ;;
        channel) settings=netlogon_kerberos=true script=winbind extra="-e KERBEROS_CHANNEL=1" ;;
    esac
    # The crowd in the ldap suite should find the end of what the server may open.
    LAB_FILES=$([ "$1" = ldap ] && echo 256) LAB_OFFSET=$2 LAB_SETTINGS=$settings tests/interop/lab.sh start "$lab" || return 1
    if [ "$1" = trust ]; then
        # A second forest, half a step up from the first.
        LAB_DOMAIN=wattle.example.test LAB_NETBIOS=WATTLE LAB_OFFSET=$(($2 + 500)) tests/interop/lab.sh start "$lab-b" || { tests/interop/lab.sh stop "$lab"; return 1; }
        DOCKER=$docker tests/interop/trust.sh "$lab" "$2" "$lab-b" $(($2 + 500)); local r=$?
        tests/interop/lab.sh stop "$lab"; tests/interop/lab.sh stop "$lab-b"
        return $r
    fi
    if [ "$1" = roles ]; then
        DOCKER=$docker tests/interop/roles.sh "$lab" "$2" "$lab-b" $(($2 + 500)); local r=$?
        tests/interop/lab.sh stop "$lab"
        return $r
    fi
    if [ "$1" = takeover ]; then
        DOCKER=$docker tests/interop/takeover.sh "$lab" "$2" "$lab-b" $(($2 + 500)); local r=$?
        tests/interop/lab.sh stop "$lab"
        return $r
    fi
    if [ "$1" = pdc ]; then
        tests/interop/pdc.sh "$lab" "$2" "$lab-b" $(($2 + 500)); local r=$?
        tests/interop/lab.sh stop "$lab"
        return $r
    fi
    if [ "$1" = cards ] || [ "$1" = spake ] || [ "$1" = proxy ] || [ "$1" = passkeys ] || [ "$1" = openid ]; then
        DOCKER=$docker "tests/interop/$1.sh" "$lab" "$2"; local r=$?
        tests/interop/lab.sh stop "$lab"
        return $r
    fi
    if [ "$1" = host ]; then
        tests/interop/host.sh "$lab"; local a=$?
        tests/interop/replication.sh "$lab" "$root/lab-second"; local b=$?
        tests/interop/lab.sh stop "$lab"
        return $((a + b))
    fi
    if [ "$1" = ldap ]; then
        tests/interop/ldap.sh "$lab" "$2"; local r=$?
        # Last, because it leaves the server with fewer connections to give.
        python3 -I tests/interop/crowd_check.py $((10636 + $2)) Red-Gum-Sap-2027 300 "$(cat "$lab.pid")"; r=$((r + $?))
        tests/interop/lab.sh stop "$lab"
        return $r
    fi
    # The name lets a run that takes too long be removed. Temporary files stay in memory, so a full
    # Docker disk does not matter.
    $docker run --rm --tmpfs /tmp:exec --name "bloodwood-$1-$$" --hostname client1 -e BLOODWOOD_OFFSET="$2" $extra -v "$PWD/tests/interop:/t:ro" bloodwood-interop bash "/t/linux-$script.sh" &
    local pid=$!
    # The guard ends its own sleep when it is told to stop, so nothing is left behind.
    ( sleep "${SUITE_LIMIT:-120}" & s=$!; trap 'kill $s; exit' TERM; wait $s; $docker rm -f "bloodwood-$1-$$" ) > /dev/null 2>&1 &
    local guard=$!
    wait $pid; local r=$?
    { kill $guard; wait $guard; } 2>/dev/null
    tests/interop/lab.sh stop "$lab"
    return $r
}
# FIRST_OFFSET keeps a run away from the ports of another one, except for the host suite, which always uses
# the ports of a lab without an offset.
offset=${FIRST_OFFSET:-0}
pids=()
for s in $suites; do
    # A round 1000 would put one suite's LDAP port on another's web services port.
    n=0; [ "$s" = host ] || { offset=$((offset + 1005)); n=$((offset + 1005)); }
    # Too many at once and clients time out, which says nothing about the server.
    while [ "$(jobs -rp | wc -l)" -ge "${JOBS:-3}" ]; do sleep 0.3; done
    ( run "$s" "$n" > "$root/$s.log" 2>&1; echo $? > "$root/$s.code" ) &
    pids+=($!)
done
wait "${pids[@]}"
bad=0
for s in $suites; do
    code=$(cat "$root/$s.code")
    echo "$s: $(grep -c '^ok' "$root/$s.log") ok, $([ "$code" = 0 ] && echo passed || echo FAILED)"
    if [ "$code" != 0 ]; then bad=1; grep -A14 '^FAIL' "$root/$s.log" || tail -20 "$root/$s.log"; fi
done
[ -n "${LAB_ROOT:-}" ] || [ $bad = 1 ] || rm -rf "$root"
exit $bad
