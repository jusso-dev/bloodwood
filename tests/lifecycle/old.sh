#!/bin/sh
# Build an older version, for the upgrade tests: old.sh [COMMIT] into build/old.
set -eu
cd "$(dirname "$0")/../.."
commit=${1:-c5825e4}
to=$PWD/build/old
[ "$(cat "$to/commit" 2> /dev/null)" = "$commit" ] && [ -x "$to/bloodwood" ] && exit 0
rm -rf build/old
mkdir -p "$to"
git archive "$commit" | tar -xf - -C "$to"
(cd "$to" && blood pkg fetch && blood build bloodwood.main -o bloodwood)
echo "$commit" > "$to/commit"
