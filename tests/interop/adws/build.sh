#!/bin/sh
# Build the web services test client for the Linux container, into tests/interop/work/adws.
# Needs the .NET 10 SDK. The packages it downloads go to a folder of its own.
set -eu
cd "$(dirname "$0")"
cache=${ADWS_CACHE:-${TMPDIR:-/tmp}/bloodwood-adws}
export NUGET_PACKAGES="$cache/packages" DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
case $(uname -m) in arm64 | aarch64) arch=arm64 ;; *) arch=x64 ;; esac
# ADWS_FEED names a folder of packages to use in place of nuget.org.
dotnet publish ${ADWS_FEED:+--source "$ADWS_FEED"} -c Release -r "linux-$arch" --self-contained --artifacts-path "$cache/build" -o ../work/adws -v quiet
