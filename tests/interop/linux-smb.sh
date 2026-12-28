#!/bin/bash
# Runs inside the client container. File sharing and remote procedure calls, checked with Samba's
# own clients.
. "$(dirname "$0")/linux-common.sh"
S=dc1.$DOMAIN
K=--use-kerberos=required
BASE="cd $DOMAIN"
smb() { smbclient "//$S/$1" $K "${@:3}" -c "$2" < /dev/null 2>&1; }
rpc() { rpcclient "$S" $K -c "$1" < /dev/null 2>&1; }
as() { echo "$2" | kinit "$1" > /dev/null; }
export -f smb rpc
export S K BASE DOMAIN

as administrator "$PASSWORD"
check "smbclient lists the shares" bash -c "smbclient -L //$S $K < /dev/null 2>&1 | tee /tmp/l | grep -q SYSVOL && grep -q NETLOGON /tmp/l"
for d in SMB2_10 SMB3_00 SMB3_02 SMB3_11; do
    check "dialect $d signs in and lists SYSVOL" bash -c "smb sysvol ls -m $d --option='client min protocol=$d' | grep -q '$DOMAIN'"
done
check "a client that starts with SMB 1 moves to SMB 2" bash -c "smb sysvol ls --option='client min protocol=NT1' | grep -q '$DOMAIN'"
check "SMB 1 alone is refused" bash -c "! smb sysvol ls -m NT1 --option='client min protocol=NT1' | grep -q '$DOMAIN'"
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

as ann New-Gum-Leaf-99
check "an ordinary user reads SYSVOL" bash -c "smb sysvol '$BASE; cd scripts; get login.bat /tmp/lb' && cmp /tmp/lb /tmp/login.bat"
check "an ordinary user cannot write to SYSVOL" bash -c "smb sysvol '$BASE; put /tmp/login.bat x.bat' | grep -q ACCESS_DENIED && smb sysvol '$BASE; del scripts\\login.bat' | grep -q ACCESS_DENIED; smb sysvol '$BASE; ls' > /tmp/o; ! grep -q x.bat /tmp/o && smb netlogon ls | grep -q login.bat"
check "an ordinary user cannot create or delete accounts" bash -c "rpc 'createdomuser sneaky' | grep -q ACCESS_DENIED && rpc 'deletedomuser bob' | grep -qi 'denied'; kinit administrator <<< '$PASSWORD' > /dev/null; rpc enumdomusers | grep -q bob && ! rpc enumdomusers | grep -q sneaky"
finish
