#!/bin/sh
# Build the older versions for the upgrade tests: the last one before the console into build/old, and the first one
# that tells web applications of sign-outs into build/old-applications.
set -eu
cd "$(dirname "$0")/../.."
old() { # COMMIT FOLDER
    to=$PWD/build/$2
    [ "$(cat "$to/commit" 2> /dev/null)" = "$1" ] && [ -x "$to/bloodwood" ] && return
    rm -rf "build/$2"
    mkdir -p "$to"
    git archive "$1" | tar -xf - -C "$to"
    (cd "$to" && blood pkg fetch && blood build bloodwood.main -o bloodwood)
    echo "$1" > "$to/commit"
}
old c5825e4 old
old 46b87a5 old-applications
