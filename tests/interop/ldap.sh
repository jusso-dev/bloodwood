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
check "entries without the sort attribute are left out" t '! view 0/99/1/0 | grep -q CN=none'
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
check "text and missing numbers are not" t 'printf "dn: CN=elm,$T\nchangetype: modify\nincrement: description\ndescription: 2\n" | change 2>&1 | grep -qi constraint && printf "dn: CN=elm,$T\nchangetype: modify\nincrement: localeID\nlocaleID: 2\n" | change 2>&1 | grep -qi "no such attribute"'
check "a range past the last value is an error, or not when asked" t 'find_all -b "CN=staff,$USERS" -s base "(cn=*)" "member;range=500-*" 2>&1 | grep -qi "operations error" && find_all -b "CN=staff,$USERS" -s base -E "!1.2.840.113556.1.4.1948" "(cn=*)" "member;range=500-*" | grep -q "^dn:"'
check "a search can say how many entries it expects" t 'find_all -b "$T" -s one -E "!1.2.840.113556.1.4.2211=::$(b64 "0\\006\\002\\001\\001\\002\\001\\003")" "(sAMAccountName=elm)" cn > /dev/null && find_all -b "$T" -s one -E "!1.2.840.113556.1.4.2211=::$(b64 "0\\006\\002\\001\\001\\002\\001\\003")" "(cn=*)" cn 2>&1 | grep -qi constraint'
check "an update tells its change number and server" t 'printf "dn: CN=fir,$T\nchangetype: modify\nreplace: description\ndescription: x\n" | change -e "!1.2.840.113556.1.4.2205" -v > $work/o 2>&1; grep -q "1.2.840.113556.1.4.2205" $work/o'
echo Mossy-Creek-Stone-21 | build/bloodwood user password elm --home "$LAB" > /dev/null
build/bloodwood user enable elm --home "$LAB" > /dev/null
check "a reset can be held to the password history" t 'P=$(printf "\"Mossy-Creek-Stone-21\"" | iconv -t UTF-16LE | base64); reset() { printf "dn: CN=elm,$T\n%schangetype: modify\nreplace: unicodePwd\nunicodePwd:: $P\n" "$1" | change 2>&1; }; reset "control: 1.2.840.113556.1.4.2239 true:: $(b64 "0\\003\\002\\001\\001")
" | grep -qi "constraint" && ! reset "" | grep -qi "constraint"'
SID=$(build/bloodwood search '(sAMAccountName=elm)' objectSid --home "$LAB" | grep -o 'S-1-5-21-[0-9-]*'); export SID
printf 'dn: CN=elm,%s\nchangetype: modify\nreplace: displayName\ndisplayName: Slippery Elm\n-\nadd: servicePrincipalName\nservicePrincipalName: HOST/elm.corp.example.test\n' "$T" | change > /dev/null
GUID=$(python3 -c "import uuid,base64,sys; print(uuid.UUID(bytes_le=base64.b64decode(sys.argv[1])))" "$(find_all -b "CN=elm,$T" objectGUID | sed -n 's/^objectGUID:: //p')"); export GUID
check "a simple bind takes every form of a name" t 'for n in "CN=elm,$T" elm@corp.example.test "CORP\\elm" corp.example.test/Trees/elm "{$GUID}" "Slippery Elm" HOST/elm.corp.example.test cifs/elm.corp.example.test "$SID" "$(printf "corp.example.test/Trees\nelm")"; do who "$n" Mossy-Creek-Stone-21 | grep -qi "CORP.elm" || { echo "not $n"; exit 1; }; done'
check "and none of them with a wrong password" t 'for n in corp.example.test/Trees/elm "{$GUID}" "Slippery Elm" HOST/elm.corp.example.test "$SID"; do ! who "$n" wrong-one 2>/dev/null || exit 1; done'
printf 'dn: CN=fir,%s\nchangetype: modify\nreplace: displayName\ndisplayName: Slippery Elm\n' "$T" | change > /dev/null
check "a display name that two people have is nobody's" t '! who "Slippery Elm" Mossy-Creek-Stone-21'
check "the global catalog answers over TLS, with the right certificate" t 'echo | $OSSL s_client -connect 127.0.0.1:$((13269 + O)) -CAfile $LAB/tls/ca.pem -verify_return_error -verify_hostname dc1.corp.example.test 2>&1 | grep -q "Verification: OK" && $OL/ldapsearch -LLL -x -H ldaps://127.0.0.1:$((13269 + O)) -D administrator@corp.example.test -w $PW -b "" "(sAMAccountName=elm)" dn | grep -q CN=elm'
check "the root DSE counts the schema when asked" t 'find_all -b "" -s base dsSchemaAttrCount dsSchemaClassCount supportedFeatures | grep -c "^dsSchema.*: [1-9][0-9]*$" | grep -qx 2 && ! find_all -b "" -s base | grep -q dsSchemaAttrCount'
echo "$fails failed"
exit $((fails > 0))
