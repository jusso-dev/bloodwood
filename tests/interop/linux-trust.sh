#!/bin/bash
# Runs inside the client container, once for each stage of trust.sh. The first forest,
# corp.example.test, is on 127.0.0.1 and the second, wattle.example.test, on 127.0.0.2. Clients know
# only the first one's DNS server, and find the second through its conditional forwarder.
. "$(dirname "$0")/linux-common.sh"
forward_lab 127.0.0.2 "$SECOND_OFFSET" 2>/dev/null
sleep 0.5
FAR=dc1.wattle.example.test NEAR=dc1.corp.example.test
K=--use-kerberos=required
export FAR NEAR K
far() { timeout 20 rpcclient "$1" $K -c "$2" < /dev/null 2>&1; }
export -f far
who() { timeout 20 ldapwhoami -N -Q -Y GSSAPI -H "ldap://$1" 2>&1; }
export -f who
case $1 in
before)
    as ann New-Gum-Leaf-99
    check "without a trust there is no ticket to the other forest" bash -c "! kvno ldap/$FAR 2>/dev/null"
    ;;
trusted)
    check "names in the other forest are found through the forwarder" bash -c "dig +short dc1.wattle.example.test | grep -qx 127.0.0.2 && dig +tcp +short _ldap._tcp.dc._msdcs.wattle.example.test SRV | grep -q dc1.wattle && dig nothing.wattle.example.test | grep -q 'status: NXDOMAIN'"
    check "a forwarded answer says it is second hand" bash -c "dig dc1.wattle.example.test | grep 'flags:' | grep -v ' aa' | grep -q ' ra'"
    check "a dead server is passed over for the next" bash -c "dig +time=6 +tries=1 +short a.spare.example.test | grep -qx 10.9.8.7"
    check "with every server dead the client is told so" bash -c "dig +time=8 +tries=1 a.dead.example.test | grep -q 'status: SERVFAIL'"
    check "two servers that forward to each other do not loop" bash -c "dig +time=9 +tries=1 a.loop.example.test | grep -q 'status: SERVFAIL' && dig +short dc1.wattle.example.test | grep -qx 127.0.0.2"
    check "many questions at once all get answers" bash -c "for i in \$(seq 1 150); do echo n\$i.many.wattle.example.test; done > /tmp/q; dig +time=5 -f /tmp/q | grep -c 'status: NXDOMAIN' | grep -qx 150"
    as ann New-Gum-Leaf-99
    check "a user gets a ticket to a service in the other forest" bash -c "kvno ldap/$FAR && klist | grep -q 'Ticket server: ldap/$FAR@WATTLE.EXAMPLE.TEST'"
    check "LDAP there knows who they are" bash -c "who $FAR | grep -qi '^u:CORP.ann'"
    check "SMB there lets them read SYSVOL" bash -c "timeout 20 smbclient //$FAR/sysvol $K -c ls < /dev/null 2>&1 | grep -q wattle.example.test"
    check "RPC there knows who they are" bash -c "far $FAR getusername | grep -qi 'ann.*CORP' && far 'ncacn_ip_tcp:$FAR[seal]' getusername | grep -qi 'ann.*CORP'"
    check "they cannot get a ticket-granting ticket there" bash -c "! kvno krbtgt/WATTLE.EXAMPLE.TEST@WATTLE.EXAMPLE.TEST 2>/dev/null"
    check "they cannot create accounts there" bash -c "far $FAR 'createdomuser sneaky' | grep -q ACCESS_DENIED"
    as ann@WATTLE.EXAMPLE.TEST New-Gum-Leaf-99
    check "the trust works the other way" bash -c "who $NEAR | grep -qi '^u:WATTLE.ann'"
    check "the same name in the other forest is another person" bash -c "timeout 20 ldapmodify -N -Q -Y GSSAPI -H ldap://$NEAR <<< \$'dn: CN=Ann Lee,CN=Users,DC=corp,DC=example,DC=test\nchangetype: modify\nreplace: telephoneNumber\ntelephoneNumber: 5' 2>&1 | grep -qi 'insufficient access'"
    as administrator "$PASSWORD"
    check "an administrator here is nobody special there" bash -c "far $FAR 'createdomuser sneaky' | grep -q ACCESS_DENIED"
    check "LSA and Netlogon list the trust" bash -c "far $NEAR enumtrust | grep -qi 'wattle' && far $NEAR 'dsr_enumtrustdom dc1 0x3f' | grep -qi 'wattle.example.test'"
    ME=$(far $NEAR 'lookupnames administrator' | grep -o 'S-1-5-21-[0-9-]*'); export ME
    as administrator@WATTLE.EXAMPLE.TEST "$PASSWORD"
    check "a group there can list someone from here, by SID" bash -c "printf 'dn: CN=Administrators,CN=Builtin,DC=wattle,DC=example,DC=test\nchangetype: modify\nadd: member\nmember: <SID=%s>\n' $ME | timeout 20 ldapmodify -N -Q -Y GSSAPI -H ldap://$FAR && timeout 20 ldapsearch -N -Q -LLL -Y GSSAPI -H ldap://$FAR -b CN=ForeignSecurityPrincipals,DC=wattle,DC=example,DC=test '(objectSid=$ME)' dn | grep -q $ME"
    check "a global group refuses them" bash -c "printf 'dn: CN=staff,CN=Users,DC=wattle,DC=example,DC=test\nchangetype: modify\nadd: member\nmember: <SID=%s>\n' ${ME%-*}-1103 | timeout 20 ldapmodify -N -Q -Y GSSAPI -H ldap://$FAR 2>&1 | grep -qi 'unwilling'"
    as administrator "$PASSWORD"
    check "now the administrator from here can work there" bash -c "far $FAR 'createdomuser helped' | tee /tmp/o; ! grep NT_STATUS /tmp/o && far $FAR enumdomusers | grep -q helped"
    ;;
half)
    as ann New-Gum-Leaf-99
    check "a password changed on one side only stops the trust" bash -c "! kvno ldap/$FAR 2>/dev/null"
    as ann@WATTLE.EXAMPLE.TEST New-Gum-Leaf-99
    check "the side that changed still takes the old one" bash -c "who $NEAR | grep -qi '^u:WATTLE.ann'"
    ;;
rotated)
    as ann New-Gum-Leaf-99
    check "the trust works again once both sides have changed" bash -c "who $FAR | grep -qi '^u:CORP.ann'"
    ;;
removed)
    as ann New-Gum-Leaf-99
    check "a trust removed over there lets nobody in" bash -c "! kvno ldap/$FAR 2>/dev/null"
    as ann@WATTLE.EXAMPLE.TEST New-Gum-Leaf-99
    check "and its own users can no longer come here" bash -c "! kvno ldap/$NEAR 2>/dev/null"
    ;;
esac
finish
