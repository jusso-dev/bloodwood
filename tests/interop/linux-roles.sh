#!/bin/bash
# Runs inside the client container, once for each stage of roles.sh. The first server, dc1, is on
# 127.0.0.1 and the second, dc2, on 127.0.0.2.
. "$(dirname "$0")/linux-common.sh"
forward_lab 127.0.0.2 "$SECOND_OFFSET" 2>/dev/null
sleep 0.5
ONE=dc1.$DOMAIN TWO=dc2.$DOMAIN B=DC=corp,DC=example,DC=test
printf '[global]\nrealm=%s\nworkgroup=CORP\nsecurity=ads\nnetbios name=CLIENT1\n' "$REALM" > /etc/samba/smb.conf
as administrator "$PASSWORD"
fsmo() { local at=$1; shift; timeout 40 samba-tool fsmo "$@" -H "ldap://$at" --use-kerberos=required -U "administrator%$PASSWORD" 2>&1; }
find_in() { ldapsearch -N -Q -LLL -o ldif-wrap=no -Y GSSAPI -H "ldap://$1" "${@:2}"; }
held() { find_in "$1" -b '' -s base validFSMOs | grep -c '^validFSMOs'; }
soon() { for _ in $(seq 1 40); do bash -c "$1" > /dev/null 2>&1 && return 0; sleep 0.25; done; bash -c "$1"; }
export -f fsmo find_in held soon
export ONE TWO B PASSWORD DOMAIN
case $1 in
move)
    check "samba-tool shows who holds each role" bash -c "fsmo $TWO show > /tmp/o; grep -q 'PdcEmulationMasterRole owner: CN=NTDS Settings,CN=DC2' /tmp/o && [ \$(grep -c 'CN=NTDS Settings,CN=DC1' /tmp/o) -ge 4 ]"
    check "each server lists the roles it holds" bash -c "[ \$(held $ONE) = 4 ] && [ \$(held $TWO) = 1 ]"
    check "DNS and the locator name one PDC emulator" bash -c "soon '[ \"\$(dig @127.0.0.1 +short _ldap._tcp.pdc._msdcs.$DOMAIN SRV | cut -d\" \" -f4)\" = $TWO. ]' && net ads lookup -S $TWO | grep -q 'Is a PDC: *yes' && net ads lookup -S $ONE | grep -q 'Is a PDC: *no'"
    find() { python3 /t/find_dc_check.py "$1" "$2" "$DOMAIN" 0x80; }; export -f find
    check "a client that needs the PDC emulator is told who is not" bash -c "find $ONE $((10049 + O)) | grep -q 'error.*1355\|error.*0x54b\|NO_SUCH_DOMAIN' && find $TWO $((10049 + SECOND_OFFSET)) | grep -qi 'found.*dc2'"
    check "policy files change only on the PDC emulator" bash -c "echo x > /tmp/x; for s in $ONE $TWO; do timeout 20 smbclient //\$s/sysvol --use-kerberos=required -c 'cd $DOMAIN\\scripts; put /tmp/x from-client.txt' < /dev/null 2>&1; done > /tmp/o; [ \$(grep -c ACCESS_DENIED /tmp/o) = 1 ] && grep -q 'putting file' /tmp/o"
    check "a file opened before the role moves cannot be changed after it" python3 /t/held_file_check.py "$TWO" "$ONE" "$DOMAIN"
    check "the role comes back" bash -c "fsmo $TWO transfer --role=pdc | grep -q 'successful'"
    check "samba-tool moves the RID master" bash -c "fsmo $TWO transfer --role=rid | grep -q 'successful'"
    check "it moves the infrastructure master" bash -c "fsmo $TWO transfer --role=infrastructure | grep -q 'successful'"
    printf 'dn: CN=Common-Name,CN=Schema,CN=Configuration,%s\nchangetype: modify\nreplace: adminDescription\nadminDescription: Changed\n' "$B" > /tmp/schema.ldif
    check "a schema change elsewhere is referred to the schema master" bash -c "timeout 20 ldapmodify -N -Q -Y GSSAPI -H ldap://$TWO -f /tmp/schema.ldif 2>&1 | grep -q 'ldap://$ONE/'"
    check "samba-tool moves the schema master" bash -c "fsmo $TWO transfer --role=schema | grep -q 'successful'"
    check "then the change works there" timeout 20 ldapmodify -N -Q -Y GSSAPI -H "ldap://$TWO" -f /tmp/schema.ldif
    cp -r /t/work/adws /tmp/adws
    kvno -q "host/$TWO"
    w() { timeout 40 /tmp/adws/adws "$TWO" action TopologyManagement/MoveADOperationMasterRole "$@" 2>&1; }; export -f w
    check "Microsoft's web service client moves the last one" bash -c "w OperationMasterRole=DomainNamingMaster Seize=false | grep -q '<WasSeized>false<' && [ \$(held $TWO) = 5 ]"
    check "a role that does not exist is refused as such" bash -c "w OperationMasterRole=Nonsense | grep -q '<ParameterName>OperationMasterRole<'"
    as ann New-Gum-Leaf-99
    check "an ordinary user cannot move a role" bash -c "printf 'dn:\nchangetype: modify\nadd: becomeRidMaster\nbecomeRidMaster: 1\n' | timeout 20 ldapmodify -N -Q -Y GSSAPI -H ldap://$ONE 2>&1 | grep -qi 'insufficient access'"
    ;;
alone)
    check "samba-tool reports that the holder is gone" bash -c "! fsmo $ONE transfer --role=rid | grep -q 'successful'"
    # For the RID master, samba-tool also calls an operation that only Samba's own server has.
    check "samba-tool seizes a role" bash -c "fsmo $ONE seize --role=infrastructure --force > /tmp/o; [ \$(held $ONE) = 1 ] && grep -q successful /tmp/o || { cat /tmp/o; held $ONE; false; }"
    cp -r /t/work/adws /tmp/adws
    kvno -q "host/$ONE"
    w() { timeout 40 /tmp/adws/adws "$ONE" action TopologyManagement/MoveADOperationMasterRole "$@" 2>&1; }; export -f w
    check "the web service refuses, or seizes when asked to" bash -c "w OperationMasterRole=SchemaMaster Seize=false | grep -q 'fault MoveADOperationMasterRoleFault' && w OperationMasterRole=SchemaMaster Seize=true | grep -q '<WasSeized>true<'"
    check "another server cannot be named as the holder" bash -c "printf 'dn: $B\nchangetype: modify\nreplace: fSMORoleOwner\nfSMORoleOwner: CN=NTDS Settings,CN=DC2,CN=Servers,CN=Default-First-Site-Name,CN=Sites,CN=Configuration,$B\n' | timeout 20 ldapmodify -N -Q -Y GSSAPI -H ldap://$ONE 2>&1 | grep -qi 'unwilling'"
    ;;
esac
finish
