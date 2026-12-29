#!/bin/bash
# Runs inside the client container. File sharing and remote procedure calls, checked with Samba's
# own clients.
. "$(dirname "$0")/linux-common.sh"
S=dc1.$DOMAIN
K=--use-kerberos=required
BASE="cd $DOMAIN"
smb() { smbclient "//$S/$1" $K "${@:3}" -c "$2" < /dev/null 2>&1; }
rpc() { rpcclient "$S" $K -c "$1" < /dev/null 2>&1; }
export -f smb rpc
export S K BASE DOMAIN

as administrator "$PASSWORD"
check "smbclient lists the shares" bash -c "smbclient -L //$S $K < /dev/null 2>&1 | tee /tmp/l | grep -q SYSVOL && grep -q NETLOGON /tmp/l"
for d in SMB3_00 SMB3_02 SMB3_11; do
    check "dialect $d signs in and lists SYSVOL" bash -c "smb sysvol ls -m $d --option='client min protocol=$d' | grep -q '$DOMAIN'"
done
check "a client that starts with SMB 1 moves to SMB 2" bash -c "smb sysvol ls --option='client min protocol=NT1' | grep -q '$DOMAIN'"
check "SMB 2.1 alone is refused" bash -c "smb sysvol ls -m SMB2_10 | grep -q 'failed: NT_STATUS_NOT_SUPPORTED'"
check "SMB 1 alone is refused" bash -c "smb sysvol ls -m NT1 --option='client min protocol=NT1' | tee /tmp/nt1 | grep -q 'negotiation.*failed' && ! grep -q '<DIR>\|  D  ' /tmp/nt1"
check "sign-in without Kerberos is refused" bash -c "! smbclient //$S/sysvol --use-kerberos=off -U 'administrator%$PASSWORD' -c ls 2>&1 | grep -q '$DOMAIN'"
check "anonymous sign-in is refused" bash -c "! smbclient //$S/sysvol -N --use-kerberos=off -c ls 2>&1 | grep -q '$DOMAIN'"

head -c 3000000 /dev/urandom > /tmp/big
printf 'echo hello\r\n' > /tmp/login.bat
check "an administrator writes a 3 MB file and reads it back whole" bash -c "smb sysvol '$BASE; put /tmp/big big.bin; get big.bin /tmp/back' && cmp /tmp/big /tmp/back"
check "names match in any case" bash -c "smb sysvol 'cd CORP.example.TEST; get BIG.BIN /tmp/back2' && cmp /tmp/big /tmp/back2"
check "folders and renames work" bash -c "smb sysvol '$BASE; mkdir t1; cd t1; put /tmp/login.bat a.bat; rename a.bat b.bat; ls' | grep -q b.bat"
check "a folder with files in it stays" bash -c "smb sysvol '$BASE; rmdir t1' | grep -q 'NOT_EMPTY'"
check "files and folders can be deleted" bash -c "smb sysvol '$BASE; del t1\\b.bat; rmdir t1; del big.bin'; ! smb sysvol '$BASE; ls' | grep -qE 't1|big.bin'"
check "NETLOGON shares the scripts folder" bash -c "smb netlogon 'put /tmp/login.bat login.bat' && smb sysvol '$BASE; cd scripts; ls' | grep -q login.bat"
check "a path cannot leave the share" bash -c "smb sysvol 'get ..\\bloodwood.conf /tmp/escape; get $DOMAIN\\..\\..\\secrets.key /tmp/escape'; [ ! -s /tmp/escape ]"

check "LSA gives the domain and its SID" bash -c "rpc lsaquery | grep -q 'Domain Name: CORP' && rpc lsaquery | grep -q 'S-1-5-21-'"
SID=$(rpc lsaquery | sed -n 's/^Domain Sid: //p'); export SID
check "LSA turns names into SIDs" bash -c "rpc 'lookupnames ann' | grep -q \"ann \$SID-.* (User: 1)\" && rpc 'lookupnames \"Domain Admins\"' | grep -q \"\$SID-512\""
check "LSA turns SIDs into names" bash -c "rpc \"lookupsids \$SID-500 S-1-5-32-544 S-1-5-11\" > /tmp/o; grep -q 'CORP.Administrator (1)' /tmp/o && grep -q 'BUILTIN.Administrators (4)' /tmp/o && grep -q 'NT AUTHORITY.Authenticated Users (5)' /tmp/o"
check "an unknown name is reported as unknown" bash -c "rpc 'lookupnames nobody-here' | grep -q NONE_MAPPED"
check "SAMR lists users, groups and local groups" bash -c "rpc enumdomusers | grep -q 'user:.ann.' && rpc enumdomgroups | grep -q 'group:.staff.' && rpc 'enumalsgroups builtin' | grep -q 'group:.Administrators.'"
check "SAMR describes a user" bash -c "rpc 'queryuser ann' | grep -q 'Full Name.*Ann Lee'"
check "SAMR lists group members" bash -c "R=\$(rpc 'lookupnames ann' | sed 's/.*-\\([0-9]*\\) .*/\\1/'); G=\$(rpc 'lookupnames staff' | sed 's/.*-\\([0-9]*\\) .*/\\1/'); rpc \"querygroupmem \$G\" | grep -q \"rid:.0x\$(printf %x \$R)\" && rpc \"queryusergroups \$R\" | grep -qi \"rid:.0x\$(printf %x \$G)\""
check "SAMR creates and deletes accounts and groups" bash -c "rpc 'createdomuser temp1' && rpc 'createdomgroup tempg' && rpc 'createdomalias templ' && rpc enumdomusers | grep -q temp1 && rpc 'deletedomuser temp1' && ! rpc enumdomusers | grep -q temp1"
check "SAMR gives the password rules" bash -c "rpc getdompwinfo | grep -q 'min_password_length: *14'"
check "net rpc reads users, groups and shares" bash -c "net rpc user -S $S $K < /dev/null | grep -q ann && net rpc group members staff -S $S $K < /dev/null | grep -q ann && net rpc share list -S $S $K < /dev/null | grep -qi sysvol"

check "Netlogon finds the domain controller and site by RPC" bash -c "for x in dsr_getdcname dsr_getdcnameex dsr_getdcnameex2; do rpc \"\$x $DOMAIN\" | grep -qi 'dc1' || { echo \$x; exit 1; }; done; rpc 'dsr_getsitename dc1' | grep -q Default-First-Site-Name"
check "Netlogon lists the domains of the forest" bash -c "rpc dsr_enumtrustdom | grep -qi '$DOMAIN'"
check "Netlogon knows no other domain" bash -c "rpc 'dsr_getdcname other.example.test' | grep -q NO_SUCH_DOMAIN"
check "LSA names the caller, and lists no trusts" bash -c "rpc getusername | grep -qi 'administrator' && ! rpc enumtrust | grep -q 'S-1-5-21'"
check "the server service describes the server" bash -c "rpc srvinfo | grep -qi 'dc1'"
check "Impacket reads share, workstation, domain, user and local group details" bash -c "kvno cifs/$S && KRB5CCNAME=/tmp/krb5cc_0 python3 $(dirname "$0")/rpc_check.py $DOMAIN"
check "SAMR describes groups and lists local group members" bash -c "G=\$(rpc 'lookupnames staff' | sed 's/.*-\\([0-9]*\\) .*/\\1/'); rpc \"querygroup \$G\" | grep -q staff && rpc 'queryaliasmem builtin 544' | grep -q \"\$SID-512\""
check "SAMR lists a user's local groups" bash -c "rpc \"queryuseraliases builtin \$SID-512\" | grep -q 'rid:.0x220'"
check "SAMR pages through accounts for display" bash -c "rpc querydispinfo | grep -q 'Ann Lee' && rpc querydispinfo2 | grep -q ann && rpc querydispinfo3 | grep -q ann"
check "SAMR gives one user's password rules" bash -c "R=\$(rpc 'lookupnames ann' | sed 's/.*-\\([0-9]*\\) .*/\\1/'); rpc \"getusrdompwinfo \$R\" | grep -q 'min_password_length.*(14)'"
check "net rpc changes group members" bash -c "net rpc group addmem staff bob -S $S $K < /dev/null && net rpc group members staff -S $S $K < /dev/null | grep -q bob && net rpc group delmem staff bob -S $S $K < /dev/null && ! net rpc group members staff -S $S $K < /dev/null | grep -q bob"
check "net rpc deletes groups" bash -c "net rpc group delete tempg -S $S $K < /dev/null && net rpc group addmem templ ann -S $S $K < /dev/null && net rpc group members templ -S $S $K < /dev/null | grep -q ann && net rpc group delmem templ ann -S $S $K < /dev/null && net rpc group delete templ -S $S $K < /dev/null; ! rpc enumdomgroups | grep -q tempg && ! rpc 'enumalsgroups domain' | grep -q templ"

check "the server says what role it has" bash -c "rpc dsroledominfo | grep -qi 'primary domain controller\\|Machine Role = \\[5\\]'"
check "Impacket reads what Windows needs to join and to edit policies" bash -c "kvno -q cifs/$S > /dev/null; KRB5CCNAME=/tmp/krb5cc_0 python3 $(dirname "$0")/windows_check.py $DOMAIN"

check "the Netlogon secure channel is off by default" bash -c "net ads join -U 'administrator%$PASSWORD' --use-kerberos=required --option='security=ads' --option='realm=$REALM' --option='workgroup=CORP' --option='netbios name=CLIENT2' 2>&1 | grep -q 'NT_STATUS_NOT_SUPPORTED'"

as ann New-Gum-Leaf-99
check "an ordinary user reads SYSVOL" bash -c "smb sysvol '$BASE; cd scripts; get login.bat /tmp/lb' && cmp /tmp/lb /tmp/login.bat"
check "an ordinary user cannot write to SYSVOL" bash -c "smb sysvol '$BASE; put /tmp/login.bat x.bat' | grep -q ACCESS_DENIED && smb sysvol '$BASE; del scripts\\login.bat' | grep -q ACCESS_DENIED; smb sysvol '$BASE; ls' > /tmp/o; ! grep -q x.bat /tmp/o && smb netlogon ls | grep -q login.bat"
check "an ordinary user cannot create or delete accounts" bash -c "rpc 'createdomuser sneaky' | grep -q ACCESS_DENIED && rpc 'deletedomuser bob' | grep -qi 'denied'; as administrator '$PASSWORD' && rpc enumdomusers | grep -q bob && ! rpc enumdomusers | grep -q sneaky"
check "requests that end too early are refused, and the server goes on" bash -c "echo '$PASSWORD' | kinit -c /tmp/short administrator && kvno -c /tmp/short cifs/dc1.$DOMAIN && KRB5CCNAME=/tmp/short python3 $(dirname "$0")/short_ioctl_check.py $DOMAIN administrator"
finish
