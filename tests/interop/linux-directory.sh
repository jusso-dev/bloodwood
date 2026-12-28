#!/bin/bash
# The directory's rules with ldap3 and samba-tool, inside the client container.
cd "$(dirname "$0")" || exit 1
. ./linux-common.sh
timeout 100 python3 directory_check.py "$PASSWORD"; fails=$((fails + $?))
finish
