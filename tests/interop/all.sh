#!/bin/bash
# Run every client suite, each against its own lab. The container suites run side by side.
#   tests/interop/all.sh [SUITE...]     SUITE: host smb rpc join kerberos winbind policy
# DOCKER names the docker command, such as "docker --context colima".
set -u
cd "$(dirname "$0")/../.." || exit 1
[ -x build/bloodwood ] || { echo "build/bloodwood is missing. Build it first" >&2; exit 1; }
docker=${DOCKER:-docker}
root=${LAB_ROOT:-$(mktemp -d)}
suites=${*:-host smb rpc join kerberos winbind policy}
run() { # suite, offset
    local lab=$root/lab-$1 settings=
    case $1 in winbind | policy) settings=allow_netlogon=true ;; esac
    LAB_OFFSET=$2 LAB_SETTINGS=$settings tests/interop/lab.sh start "$lab" || return 1
    if [ "$1" = host ]; then
        tests/interop/host.sh "$lab"; local a=$?
        tests/interop/replication.sh "$lab" "$root/lab-second"; local b=$?
        tests/interop/lab.sh stop "$lab"
        return $((a + b))
    fi
    # The name lets a run that takes too long be removed.
    $docker run --rm --name "bloodwood-$1-$$" --hostname client1 -e BLOODWOOD_OFFSET="$2" -v "$PWD/tests/interop:/t:ro" bloodwood-interop bash "/t/linux-$1.sh" &
    local pid=$!
    ( sleep "${SUITE_LIMIT:-120}"; $docker rm -f "bloodwood-$1-$$" ) > /dev/null 2>&1 &
    local guard=$!
    wait $pid; local r=$?
    { pkill -P $guard; kill $guard; wait $guard; } 2>/dev/null
    tests/interop/lab.sh stop "$lab"
    return $r
}
offset=0
pids=()
for s in $suites; do
    n=0; [ "$s" = host ] || { offset=$((offset + 1000)); n=$((offset + 1000)); }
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
