#!/bin/bash
# LDAP controls and options with OpenLDAP's clients, on the host against a running lab.
#   tests/interop/ldap.sh LAB OFFSET
set -u
LAB=$1 O=$2
cd "$(dirname "$0")/../.." || exit 1
OL=${OPENLDAP_BIN:-/opt/homebrew/opt/openldap/bin}; [ -d "$OL" ] || OL=/usr/bin
OSSL=${OPENSSL:-/opt/homebrew/opt/openssl@3/bin/openssl}; [ -x "$OSSL" ] || OSSL=openssl
BASE=DC=corp,DC=example,DC=test USERS=CN=Users,$BASE PW=Red-Gum-Sap-2027
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fails=0
check() {
    local name=$1; shift
    if out=$("$@" 2>&1); then echo "ok    $name"; else echo "FAIL  $name"; echo "$out" | sed 's/^/      /' | tail -12; fails=$((fails + 1)); fi
}
t() { bash -c "$1"; }
# The certificate names the host, and these clients go by address.
export LDAPTLS_REQCERT=allow LAB O OL OSSL BASE USERS PW work
find_all() { "$OL/ldapsearch" -LLL -o ldif-wrap=no -x -H "ldaps://127.0.0.1:$((10636 + O))" -D administrator@corp.example.test -w "$PW" "$@"; }
change() { "$OL/ldapmodify" -x -H "ldaps://127.0.0.1:$((10636 + O))" -D administrator@corp.example.test -w "$PW" "$@"; }
who() { "$OL/ldapwhoami" -x -H "ldaps://127.0.0.1:$((10636 + O))" -D "$1" -w "$2"; }
names() { grep '^sAMAccountName' | cut -d' ' -f2 | paste -sd' ' -; }
b64() { printf "$1" | base64; }
export -f find_all change who names b64

for n in alder birch cedar doug elm fir gum hazel iris jarrah; do
    printf 'dn: CN=%s,OU=Trees,%s\nobjectClass: user\nsAMAccountName: %s\nemployeeNumber: 7\ncountryCode: 40\n\n' "$n" "$BASE" "$n"
done > "$work/trees.ldif"
printf 'dn: CN=none,OU=Trees,%s\nobjectClass: contact\n\n' "$BASE" >> "$work/trees.ldif"
{ printf 'dn: OU=Trees,%s\nobjectClass: organizationalUnit\n\n' "$BASE"; cat "$work/trees.ldif"; } | "$OL/ldapadd" -x -H "ldaps://127.0.0.1:$((10636 + O))" -D administrator@corp.example.test -w "$PW" > /dev/null || fails=1
T="OU=Trees,$BASE"; export T
# After a window ldapsearch asks for the next one, for ever once its input has ended. So stop it.
view() {
    local f; f=$(mktemp -u "$work/view.XXXXXX"); mkfifo "$f"
    ( exec "$OL/ldapsearch" -LLL -o ldif-wrap=no -x -H "ldaps://127.0.0.1:$((10636 + O))" -D administrator@corp.example.test -w "$PW" -b "$T" -s one \
        -E '!sss='"${2:-sAMAccountName}" -E "!vlv=$1" '(objectClass=*)' sAMAccountName < /dev/null > "$f" 2> /dev/null ) &
    local p=$!
    sed '/^# vlvResult/q' < "$f"
    kill "$p" 2> /dev/null; wait "$p" 2> /dev/null; rm -f "$f"
}
export -f view

check "a list view starts at an offset" t 'view 1/2/4/0 > $work/o; [ "$(names < $work/o)" = "cedar doug elm fir" ] && grep -q "vlvResult: pos=4 count=10" $work/o'
check "it starts at a value" t '[ "$(view 0/1:f | names)" = "fir gum" ] && [ "$(view 2/0:zzz | names)" = "iris jarrah" ]'
check "it scales an offset by the count that the client believes" t 'view 0/0/50/100 | grep -q "pos=5 count=10" && view 0/0/100/100 | names | grep -qx jarrah'
check "it runs backwards" t 'a=$(view 0/2/1/0 -sAMAccountName | names) b=$(view 0/1:f -sAMAccountName | names); echo "$a, $b"; [ "$a, $b" = "jarrah iris hazel, elm doug" ]'
check "entries without the sort attribute are left out" t 'view 0/99/1/0 > $work/o; grep -q CN=jarrah $work/o && ! grep -q CN=none $work/o'
check "offset 0 of 0 is the last entry" t '[ "$(view 1/5/0/0 | names)" = "iris jarrah" ]'
# Four entries fit the window, and the client takes two.
check "a window that is cut short says so" t 'find_all -z 2 -b "$T" -s one -E "!sss=sAMAccountName" -E "!2.16.840.1.113730.3.4.9=::$(b64 "0\\016\\002\\001\\001\\002\\001\\002\\240\\006\\002\\001\\003\\002\\001\\000")" "(objectClass=*)" sAMAccountName > $work/o 2>&1; grep -qi "size limit exceeded" $work/o && [ "$(names < $work/o)" = "birch cedar" ]'
SOFT=$(python3 -c 'import base64
def t(k, *v): b = b"".join(v); return bytes([k, len(b)]) + b
print(base64.b64encode(t(48, t(48, t(4, b"1.2.840.113556.1.4.2210"), t(4, t(48, t(2, b"\3")))))).decode())'); export SOFT
check "a soft limit ends a paged search on its last page" t 'find_all -b "$T" -s one -E "!sss=sAMAccountName" -E "!1.2.840.113556.1.4.2206=::$SOFT" -E pr=2/noprompt "(sAMAccountName=*)" sAMAccountName > $work/o 2>&1; grep -qi "size limit exceeded" $work/o && [ "$(names < $work/o)" = "alder birch cedar" ]'
# The client will not send this by itself, so give it the bytes: no entries around offset 1 of 0.
check "a list view without an order is refused as such" t 'find_all -b "$T" -E "!2.16.840.1.113730.3.4.9=::$(b64 "0\\016\\002\\001\\000\\002\\001\\000\\240\\006\\002\\001\\001\\002\\001\\000")" "(objectClass=*)" cn 2>&1 | grep -qi "sort control\|(60)"'
change > /dev/null <<LDIF
dn: CN=staff,$USERS
changetype: modify
add: member
member: CN=elm,OU=Trees,$BASE
member: CN=gum,OU=Trees,$BASE
LDIF
check "a search runs over the members of a group" t 'find_all -b "CN=staff,$USERS" -s base -E "!1.2.840.113556.1.4.1504=::$(b64 "0\\010\\004\\006member")" "(sAMAccountName=*m)" sAMAccountName > $work/o; [ "$(names < $work/o | tr " " "\n" | sort | paste -sd" " -)" = "elm gum" ]'
check "and only from base scope, over an attribute that holds names" t 'find_all -b "$USERS" -s sub -E "!1.2.840.113556.1.4.1504=::$(b64 "0\\010\\004\\006member")" "(cn=*)" cn 2>&1 | grep -qi unwilling && find_all -b "CN=staff,$USERS" -s base -E "!1.2.840.113556.1.4.1504=::$(b64 "0\\004\\004\\002cn")" "(cn=*)" cn 2>&1 | grep -qi "invalid syntax\|invalid attribute"'
check "numbers are incremented in one step" t 'printf "dn: CN=elm,$T\nchangetype: modify\nincrement: countryCode\ncountryCode: 2\n" | change && find_all -b "CN=elm,$T" countryCode | grep -qx "countryCode: 42"'
check "and decremented, but not past what fits" t 'step() { printf "dn: CN=elm,$T\nchangetype: modify\nincrement: $1\n$1: $2\n" | change 2>&1; }; step countryCode -2 > /dev/null; step countryCode -41 | grep -qi constraint && find_all -b "CN=elm,$T" countryCode | grep -qx "countryCode: 40" && printf "dn: CN=elm,$T\nchangetype: modify\nadd: localeID\nlocaleID: 2147483647\n" | change > /dev/null && step localeID 1 | grep -qi constraint && find_all -b "CN=elm,$T" localeID | grep -qx "localeID: 2147483647" && printf "dn: CN=elm,$T\nchangetype: modify\ndelete: localeID\n" | change > /dev/null'
check "text and missing numbers are not" t 'printf "dn: CN=elm,$T\nchangetype: modify\nincrement: description\ndescription: 2\n" | change 2>&1 | grep -qi constraint && printf "dn: CN=elm,$T\nchangetype: modify\nincrement: localeID\nlocaleID: 2\n" | change 2>&1 | grep -qi "no such attribute"'
check "a range past the last value is an error, or not when asked" t 'find_all -b "CN=staff,$USERS" -s base "(cn=*)" "member;range=500-*" 2>&1 | grep -qi "operations error" && find_all -b "CN=staff,$USERS" -s base -E "!1.2.840.113556.1.4.1948" "(cn=*)" "member;range=500-*" | grep -q "^dn:"'
check "a range with the largest end there is gives every value" t 'find_all -b "CN=staff,$USERS" -s base "(cn=*)" "member;range=0-18446744073709551615" | grep -c "^member;range=0-\*: CN=" | grep -qx 3'
check "a search can say how many entries it expects" t 'find_all -b "$T" -s one -E "!1.2.840.113556.1.4.2211=::$(b64 "0\\006\\002\\001\\001\\002\\001\\003")" "(sAMAccountName=elm)" cn > /dev/null && find_all -b "$T" -s one -E "!1.2.840.113556.1.4.2211=::$(b64 "0\\006\\002\\001\\001\\002\\001\\003")" "(cn=*)" cn 2>&1 | grep -qi constraint'
check "an update tells its change number and server" t 'printf "dn: CN=fir,$T\nchangetype: modify\nreplace: description\ndescription: x\n" | change -e "!1.2.840.113556.1.4.2205" -v > $work/o 2>&1; grep -q "1.2.840.113556.1.4.2205 false MF" $work/o'
echo Mossy-Creek-Stone-21 | build/bloodwood user password elm --home "$LAB" > /dev/null
build/bloodwood user enable elm --home "$LAB" > /dev/null
printf 'dn: %s\nchangetype: modify\nreplace: minPwdAge\nminPwdAge: 0\n' "$BASE" | change > /dev/null
check "a reset can be held to the password history" t 'P=$(printf "\"Mossy-Creek-Stone-21\"" | iconv -t UTF-16LE | base64); reset() { printf "dn: CN=elm,$T\n%schangetype: modify\nreplace: unicodePwd\nunicodePwd:: $P\n" "$1" | change 2>&1; }; reset "control: 1.2.840.113556.1.4.2239 true:: $(b64 "0\\003\\002\\001\\001")
" | grep -qi "constraint" && ! reset "" | grep -qi "constraint"'
SID=$(build/bloodwood search '(sAMAccountName=elm)' objectSid --home "$LAB" | grep -o 'S-1-5-21-[0-9-]*'); export SID
printf 'dn: CN=elm,%s\nchangetype: modify\nreplace: displayName\ndisplayName: Slippery Elm\n-\nadd: servicePrincipalName\nservicePrincipalName: HOST/elm.corp.example.test\n' "$T" | change > /dev/null
GUID=$(python3 -c "import uuid,base64,sys; print(uuid.UUID(bytes_le=base64.b64decode(sys.argv[1])))" "$(find_all -b "CN=elm,$T" objectGUID | sed -n 's/^objectGUID:: //p')"); export GUID
check "a simple bind takes every form of a name" t 'for n in "CN=elm,$T" elm@corp.example.test "CORP\\elm" corp.example.test/Trees/elm "{$GUID}" "Slippery Elm" HOST/elm.corp.example.test cifs/elm.corp.example.test "$SID" "$(printf "corp.example.test/Trees\nelm")"; do who "$n" Mossy-Creek-Stone-21 | grep -qi "CORP.elm" || { echo "not $n"; exit 1; }; done'
check "and none of them with a wrong password" t 'for n in corp.example.test/Trees/elm "{$GUID}" "Slippery Elm" HOST/elm.corp.example.test "$SID"; do ! who "$n" wrong-one 2>/dev/null || exit 1; done'
printf 'dn: CN=fir,%s\nchangetype: modify\nreplace: displayName\ndisplayName: Slippery Elm\n' "$T" | change > /dev/null
check "a display name that two people have is nobody's" t '! who "Slippery Elm" Mossy-Creek-Stone-21'
# A name that leads to a group must not leave a failed sign-in behind, which would block later changes.
check "a bind as a group fails and leaves the group alone" t 'for n in "corp.example.test/Users/Domain Admins" "CN=Domain Admins,$USERS" corp.example.test; do ! who "$n" wrong-one 2>/dev/null || exit 1; done; printf "dn: CN=Domain Admins,$USERS\nchangetype: modify\nreplace: description\ndescription: x\n" | change && ! find_all -b "CN=Domain Admins,$USERS" "*" badPwdCount | grep -q badPwd && ! find_all -b "$BASE" -s base badPwdCount | grep -q badPwd'
cat > "$work/owner.py" <<'PY'
import base64, subprocess, sys
# The owner of an object ends a descriptor that holds nothing else.
def read(args):
    out = subprocess.run(["bash", "-c", 'find_all "$@"', "-", *args], capture_output=True, text=True).stdout
    return base64.b64decode(next(l for l in out.splitlines() if ":: " in l).split(":: ")[1])
owner = read(["-b", sys.argv[1], "-s", "base", "-E", "!1.2.840.113556.1.4.801=::MAMCAQE=", "nTSecurityDescriptor"])[20:]
sid = read(["-b", sys.argv[2], "-s", "base", "objectSid"])
print(owner.hex(), sid.hex()); sys.exit(owner != sid)
PY
OWNER="control: 1.2.840.113556.1.4.2255 true:: $(python3 -c 'import base64, sys; s = sys.argv[1].encode(); print(base64.b64encode(bytes([4, len(s)]) + s).decode())' "$SID")"; export OWNER
check "an administrator names the owner of a new object" t 'printf "dn: CN=owned,$T\n$OWNER\nchangetype: add\nobjectClass: contact\n" | change && python3 $work/owner.py "CN=owned,$T" "CN=elm,$T"'
check "a user who adds a computer by quota does not become its owner" t 'printf "dn: $BASE\nchangetype: modify\nreplace: ms-DS-MachineAccountQuota\nms-DS-MachineAccountQuota: 1\n" | change > /dev/null; printf "dn: CN=PC1,CN=Computers,$BASE\n$OWNER\nchangetype: add\nobjectClass: computer\nsAMAccountName: PC1\$\n" | $OL/ldapmodify -x -H "ldaps://127.0.0.1:$((10636 + O))" -D elm@corp.example.test -w Mossy-Creek-Stone-21 && python3 $work/owner.py "CN=PC1,CN=Computers,$BASE" "CN=Domain Admins,$USERS"'
check "a deleted user cannot sign in, and gives up its display name" t 'printf "dn: CN=fir,$T\nchangetype: modify\ndelete: displayName\n" | change > /dev/null; build/bloodwood feature enable recycle-bin --home $LAB && who "{$GUID}" Mossy-Creek-Stone-21 && $OL/ldapdelete -x -H "ldaps://127.0.0.1:$((10636 + O))" -D administrator@corp.example.test -w $PW "CN=elm,$T" && for n in "{$GUID}" "<GUID=$GUID>" "Slippery Elm" "$SID"; do ! who "$n" Mossy-Creek-Stone-21 2>/dev/null || { echo "$n still works"; exit 1; }; done; printf "dn: CN=fir,$T\nchangetype: modify\nreplace: displayName\ndisplayName: Slippery Elm\n" | change > /dev/null; echo Mossy-Creek-Stone-22 | build/bloodwood user password fir --home $LAB; build/bloodwood user enable fir --home $LAB; who "Slippery Elm" Mossy-Creek-Stone-22'
# Controls that change how an operation works. `seq` is a sequence of one small number.
seq() { b64 "0\\003\\002\\001\\$(printf %03o "$1")"; }; export -f seq
printf 'dn: OU=Bin,%s\nobjectClass: organizationalUnit\n\ndn: CN=a,OU=Bin,%s\nobjectClass: contact\n\ndn: OU=deep,OU=Bin,%s\nobjectClass: organizationalUnit\n\ndn: CN=b,OU=deep,OU=Bin,%s\nobjectClass: contact\n' "$BASE" "$BASE" "$BASE" "$BASE" | "$OL/ldapadd" -x -H "ldaps://127.0.0.1:$((10636 + O))" -D administrator@corp.example.test -w "$PW" > /dev/null
# Without -LLL, ldapsearch also prints references.
refs() { "$OL/ldapsearch" -x -H "ldaps://127.0.0.1:$((10636 + O))" -D administrator@corp.example.test -w "$PW" -b "$BASE" "$@" "(cn=no such)" cn | grep -c "^ref: ldap"; }; export -f refs
check "references to other naming contexts can be left out" t '[ "$(refs)" -ge 1 ] && [ "$(refs -E "!1.2.840.113556.1.4.1339")" = 0 ] && [ "$(refs -E "!1.2.840.113556.1.4.1340=::$(seq 1)")" = 0 ]'
check "one search covers every naming context" t 'find_all -b "" -E "!1.2.840.113556.1.4.1340=::$(seq 2)" "(|(sAMAccountName=gum)(cn=Partitions)(cn=Schema))" cn > $work/o; grep -q "^dn: CN=gum" $work/o && grep -q "^dn: CN=Partitions" $work/o && grep -q "^dn: CN=Schema" $work/o'
check "names carry a GUID and SID, in either form" t 'long() { find_all -b "$BASE" "$@" "(sAMAccountName=gum)" cn | sed -n "s/^dn:: //p" | base64 -d; }; long -E "!1.2.840.113556.1.4.529=::$(seq 1)" | grep -Eq "^<GUID=[0-9a-f-]{36}>;<SID=S-1-5-21-[0-9-]+>;CN=gum,$T" && long -E "!1.2.840.113556.1.4.529" | grep -Eq "^<GUID=[0-9a-f]{32}>;<SID=0105[0-9a-f]+>;CN=gum,$T"'
check "a value that is there already is an error, or not when asked" t 'again() { printf "dn: CN=staff,$USERS\n$1changetype: modify\nadd: member\nmember: CN=gum,$T\n-\ndelete: member\nmember: CN=hazel,$T\n" | change 2>&1; }; again "" | grep -qi "exists" && again "control: 1.2.840.113556.1.4.1413 true
" | grep -qi "modifying entry" && ! again "control: 1.2.840.113556.1.4.1413 true
" | grep -qi "ldap_modify"'
check "a descriptor comes back in the parts asked for" t 'part() { find_all -b "$BASE" -E "!1.2.840.113556.1.4.801=::$(seq $1)" "(sAMAccountName=gum)" nTSecurityDescriptor | sed -n "s/^nTSecurityDescriptor:: //p" | base64 -d | xxd -p -c 99999; }; o=$(part 1) d=$(part 4); [ "${o:8:8}" != 00000000 ] && [ "${o:32:8}" = 00000000 ] && [ "${d:8:8}" = 00000000 ] && [ "${d:32:8}" != 00000000 ]'
check "a delete stops at an object with children, unless told to take them" t 'gone() { printf "dn: OU=Bin,$BASE\n$1changetype: delete\n" | change 2>&1; }; gone "" | grep -qi "non-leaf\|(66)" && find_all -b "CN=b,OU=deep,OU=Bin,$BASE" cn | grep -q "^cn: b" && ! gone "control: 1.2.840.113556.1.4.805 true
" | grep -qi "ldap_delete" && find_all -b "OU=Bin,$BASE" cn 2>&1 | grep -qi "no such object"'
check "recycled objects show with their own control only" t '$OL/ldapdelete -x -H "ldaps://127.0.0.1:$((10636 + O))" -D administrator@corp.example.test -w $PW "CN=jarrah,$T"; q() { find_all -b "$BASE" -E "$1" "(sAMAccountName=jarrah)" sAMAccountName isRecycled; }; dn=$(q "!1.2.840.113556.1.4.417" | tr -d "\n" | sed -n "s/^dn:* //p"); [ -n "$dn" ] && G=$(find_all -b "$BASE" -E "!1.2.840.113556.1.4.417" "(sAMAccountName=jarrah)" objectGUID | sed -n "s/^objectGUID:: //p" | python3 -c "import uuid,base64,sys; print(uuid.UUID(bytes_le=base64.b64decode(sys.stdin.read())))") && printf "dn: <GUID=$G>\ncontrol: 1.2.840.113556.1.4.417 true\nchangetype: delete\n" | change > /dev/null && show() { find_all -b "$BASE" -E "$1" "(objectGUID=$(python3 -c "import uuid,sys; print(\"\".join(\"\\\\%02x\" % b for b in uuid.UUID(sys.argv[1]).bytes_le))" $G))" isRecycled; }; ! show "!1.2.840.113556.1.4.417" | grep -q "^dn" && show "!1.2.840.113556.1.4.2064" | grep -q "isRecycled: TRUE"'
check "controls that need nothing done here are taken" t 'for c in 1.2.840.113556.1.4.619 "1.2.840.113556.1.4.1338 true:: $(b64 "0\\007\\002\\001\\000\\004\\002\\000\\000")"; do printf "dn: CN=gum,$T\ncontrol: ${c/ true::/ true::}\nchangetype: modify\nreplace: description\ndescription: x\n" | sed "s/^\(control: [0-9.]*\)\$/\1 true/" | change > /dev/null || exit 1; done; find_all -b "$T" -E "!1.2.840.113556.1.4.2065" "(sAMAccountName=gum)" cn | grep -q "^cn: gum"'
check "an unknown control is refused when it matters, and else passed over" t 'find_all -b "$T" -E "!1.2.3.4" "(sAMAccountName=gum)" cn 2>&1 | grep -qi "critical extension" && find_all -b "$T" -E "1.2.3.4" "(sAMAccountName=gum)" cn | grep -q "^cn: gum"'
check "a policy with a name that is not quite a GUID does no harm" t 'printf "dn:: %s\nobjectClass: groupPolicyContainer\ngPCFileSysPath: x\n" "$(printf "CN={%sé,CN=Policies,CN=System,%s" aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa "$BASE" | base64 | tr -d "\n")" | $OL/ldapadd -x -H "ldaps://127.0.0.1:$((10636 + O))" -D administrator@corp.example.test -w $PW; sleep 1.5; find_all -b "$T" "(sAMAccountName=gum)" cn | grep -q "^cn: gum"'
check "the global catalog answers over TLS, with the right certificate" t 'echo | $OSSL s_client -connect 127.0.0.1:$((13269 + O)) -CAfile $LAB/tls/ca.pem -verify_return_error -verify_hostname dc1.corp.example.test 2>&1 | grep -q "Verification: OK" && $OL/ldapsearch -LLL -x -H ldaps://127.0.0.1:$((13269 + O)) -D administrator@corp.example.test -w $PW -b "" "(sAMAccountName=gum)" dn | grep -q CN=gum'
only_if() { printf "dn: CN=gum,$T\nchangetype: modify\nreplace: description\ndescription: $2\n\n" | change -e "!assert=$1"; }; export -f only_if
check "a change can depend on what the object holds, and is refused once that has changed (RFC 4528)" t 'only_if "(sAMAccountName=gum)" first && only_if "(description=first)" second && ! only_if "(description=first)" third > $work/o 2>&1 && grep -q "(122)" $work/o && find_all -b "$T" "(sAMAccountName=gum)" description | grep -qx "description: second"'
check "the root DSE counts the schema when asked" t 'find_all -b "" -s base dsSchemaAttrCount dsSchemaClassCount supportedFeatures | grep -c "^dsSchema.*: [1-9][0-9]*$" | grep -qx 2 && ! find_all -b "" -s base | grep -q dsSchemaAttrCount'
echo "$fails failed"
exit $((fails > 0))
