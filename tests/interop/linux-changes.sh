#!/bin/bash
# Follow changes in the directory with ldap3, inside the client container.
cd "$(dirname "$0")" || exit 1
. ./linux-common.sh
timeout 90 python3 changes_check.py "$PASSWORD"; fails=$((fails + $?))
finish
