#!/bin/bash
# Runs inside the client container. Active Directory Web Services, used by a client built on
# Microsoft's WCF libraries. Build it first with tests/interop/adws/build.sh.
. "$(dirname "$0")/linux-common.sh"
S=dc1.$DOMAIN
B=DC=corp,DC=example,DC=test
U=CN=Users,$B
[ -x /t/work/adws/adws ] || { echo "FAIL  the web services client is missing: run tests/interop/adws/build.sh"; exit 1; }
# Starting it from the shared folder takes several times as long.
cp -r /t/work/adws /tmp/adws
w() { timeout 25 /tmp/adws/adws "$S" "$@" 2>&1; }
export -f w
export S B U

as administrator "$PASSWORD"
check "the root DSE names the domain" bash -c "w get rootdse defaultNamingContext dnsHostName | tr -d '\n' | grep -q '>$B<.*>$S<'"
check "a search finds a user, with binary and synthetic attributes" bash -c "w search $B subtree '(sAMAccountName=ann)' 10 objectSid sAMAccountName ad:container-hierarchy-parent ad:distinguishedName > /tmp/o; grep -q '>CN=Ann Lee,$U<' /tmp/o && grep -A1 container-hierarchy-parent /tmp/o | grep -qE '>[0-9a-f-]{36}<' && grep -A1 objectSid /tmp/o | grep -q 'base64Binary.*>AQUAAAAAAAUV'"
check "a search without a selection gives everything" bash -c "[ \$(w search $B subtree '(sAMAccountName=ann)' 10 | grep -c '<addata:') -gt 25 ]"
check "a search comes in pages, each object once" bash -c "w search $B subtree '(objectClass=group)' 7 ad:distinguishedName > /tmp/o; [ \$(grep -c '<!-- page' /tmp/o) -gt 5 ] && [ \$(grep -c 'CN=' /tmp/o) -gt 40 ] && [ -z \"\$(grep 'CN=' /tmp/o | sort | uniq -d)\" ]"
check "it holds as many groups as LDAP finds" bash -c "[ \$(grep -c 'CN=' /tmp/o) = \$(ldapsearch -N -Q -LLL -Y GSSAPI -H ldap://$S -b $B -E pr=500/noprompt '(objectClass=group)' 1.1 | grep -c '^dn:') ]"
check "a sorted search is in order, up and down, across pages" bash -c "names() { w search $U onelevel '(objectClass=user)' 2 sAMAccountName \$1 | grep -A1 '<addata:sAM' | grep -o '>[^<]*<' | grep -v '^><'; }; names sort:sAMAccountName > /tmp/a; names sort:-sAMAccountName > /tmp/d; [ \$(wc -l < /tmp/a) -gt 5 ] && sort -f -c /tmp/a && [ \"\$(tac /tmp/a)\" = \"\$(cat /tmp/d)\" ]"
check "an object is made" bash -c "w create $U 'CN=Web Wren' objectClass=user sAMAccountName=wren 'description=Made over SOAP' otherTelephone=1 otherTelephone=2 | grep -qE 'objectReferenceProperty>[0-9a-f-]{36}<'"
check "LDAP sees it" bash -c "[ \$(ldapsearch -N -Q -LLL -Y GSSAPI -H ldap://$S -b $U '(sAMAccountName=wren)' description otherTelephone | grep -cE '^(description: Made over SOAP|otherTelephone: [12])') = 3 ]"
check "making it again is refused as such" bash -c "w create $U 'CN=Web Wren' objectClass=user sAMAccountName=wren2 | grep -q 'fault AlreadyExists'"
check "values are added, replaced and removed" bash -c "D='CN=Web Wren,$U'; w put \"\$D\" add otherTelephone 3 && w put \"\$D\" delete otherTelephone 1 && w put \"\$D\" replace description 'Second text' && w put \"\$D\" delete description && w get \"\$D\" otherTelephone description > /tmp/o && [ \$(grep -c 'ad:value' /tmp/o) = 2 ] && ! grep -q '>1<' /tmp/o"
check "a binary value survives the trip" bash -c "w put 'CN=Web Wren,$U' replace jpegPhoto base64:AAH/gA== && w get 'CN=Web Wren,$U' jpegPhoto | grep -q '>AAH/gA==<'"
check "an object is renamed and moved" bash -c "w put 'CN=Web Wren,$U' replace ad:relativeDistinguishedName 'CN=Web Robin' && w put 'CN=Web Robin,$U' replace ad:container-hierarchy-parent CN=Computers,$B && w get 'CN=Web Robin,CN=Computers,$B' sAMAccountName | grep -q '>wren<'"
check "a member named by GUID is added, and a range gives part of the list" bash -c "G=\$(w get 'CN=Bob Tan,$U' ad:objectReferenceProperty | grep -oE '[0-9a-f-]{36}' | head -1); w put CN=staff,$U add member \$G && w get CN=staff,$U 'member;1-*' | tr -d '\n' | grep -q 'RangeLow=\"1\" RangeHigh=\"\\*\"> *<ad:value[^>]*>CN=Bob Tan,$U<'"
check "an object is deleted, and is then gone" bash -c "w delete 'CN=Web Robin,CN=Computers,$B' && w get 'CN=Web Robin,CN=Computers,$B' cn | grep -q 'fault DestinationUnreachable'"
check "deleted objects show when a control asks for them" bash -c "! w search $B subtree '(sAMAccountName=wren)' 5 name | grep -q Robin && ADWS_CONTROLS='1.2.840.113556.1.4.417' w search $B subtree '(sAMAccountName=wren)' 5 name | grep -q Robin"
check "searches have limits, and end when released" bash -c "w limits > /tmp/o; grep -q GetStatusResponse /tmp/o && grep -q RenewResponse /tmp/o && grep -q 'five at once' /tmp/o && grep -q 'fault EnumerationContextLimitExceeded' /tmp/o"
check "bad filters, names and services are refused as such" bash -c "w search $B subtree '(((' 5 | grep -q 'fault CannotProcessFilter' && w search $B subtree '(cn=*)' 5 nonsense | grep -q 'fault InvalidPropertyFault' && ADWS_INSTANCE=ldap:50000 w get rootdse | grep -q 'fault EndpointUnavailable'"
check "the global catalog answers, and cannot be changed" bash -c "export ADWS_INSTANCE=ldap:3268; w search '' subtree '(sAMAccountName=ann)' 5 name | grep -q 'Ann Lee' && w put 'CN=Ann Lee,$U' replace description x | grep -q 'fault EndpointUnavailable'"
check "it says that it offers web services" bash -c "printf '[global]\nrealm=%s\nworkgroup=CORP\n' $REALM > /etc/samba/smb.conf; net ads lookup -S $S | grep -q 'Web Services: *yes'"

as ann New-Gum-Leaf-99
check "an ordinary user reads, and cannot change others" bash -c "w get 'CN=Bob Tan,$U' name | grep -q 'Bob Tan' && w put 'CN=Bob Tan,$U' replace description x | grep -q 'fault AccessDenied' && w delete 'CN=Bob Tan,$U' | grep -q 'fault AccessDenied' && w create $U CN=x objectClass=user sAMAccountName=x | grep -q 'fault AccessDenied'"
check "secrets are never shown" bash -c "w get 'CN=Ann Lee,$U' unicodePwd ntPwdHistory supplementalCredentials > /tmp/o; ! grep -q 'ad:value' /tmp/o"
kdestroy
check "nobody gets in without a ticket" bash -c "w get rootdse dnsHostName | grep -qi 'exception' && ! w get rootdse dnsHostName | grep -q '$B'"
finish
