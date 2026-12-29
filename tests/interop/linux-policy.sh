#!/bin/bash
# Runs inside the client container. Samba's policy editor makes, fills and checks policies, and a
# member applies one. The lab needs LAB_SETTINGS=allow_netlogon=true.
. "$(dirname "$0")/linux-common.sh"
S=dc1.$DOMAIN
printf '[global]\nrealm=%s\nworkgroup=CORP\nsecurity=ads\nnetbios name=CLIENT1\nkerberos method=secrets and keytab\n' "$REALM" > /etc/samba/smb.conf
A="-H ldap://$S --use-kerberos=required -U administrator%$PASSWORD"
K=--use-kerberos=required
gpo() { timeout 60 samba-tool gpo "$@" $A 2>&1; }
smb() { smbclient "//$S/sysvol" $K -c "$1" < /dev/null 2>&1; }
export -f gpo smb
export A S K DOMAIN
P="$DOMAIN\\Policies"; export P

as administrator "$PASSWORD"
check "samba-tool lists the two default policies" bash -c "gpo listall | tee /tmp/l | grep -q 'Default Domain Policy' && grep -q 'Default Domain Controllers Policy' /tmp/l"
check "samba-tool creates a policy with its files" bash -c "gpo create 'Desk rules' | tee /tmp/c; grep -q '^GPO .Desk rules. created' /tmp/c"
ID=$(grep -o '{[0-9A-F-]*}' /tmp/c | head -1); export ID
check "folder permissions match every policy (gpo aclcheck)" bash -c "gpo aclcheck > /tmp/a && ! grep ERROR /tmp/a"
check "samba-tool edits a policy: message of the day" bash -c "gpo manage motd set \$ID 'Snowgum says hello' && gpo manage motd list \$ID | grep -q 'Snowgum says hello'"
check "samba-tool edits a policy: password settings" bash -c "gpo manage security set \$ID MinimumPasswordAge 2 && gpo manage security list \$ID | grep -q 'MinimumPasswordAge = 2'"
check "samba-tool downloads a policy" bash -c "mkdir -p /tmp/f && gpo fetch \$ID --tmpdir /tmp/f && find /tmp/f -name GPT.INI | grep -q ."
check "the version file matches the directory" bash -c "V=\$(gpo show \$ID | sed -n 's/^version *: //p') && smb \"cd $DOMAIN; cd Policies; cd \$ID; get GPT.INI /tmp/gpt\" && [ \"\$V\" -gt 0 ] && tr -d ' \r' < /tmp/gpt | grep -qx \"Version=\$V\""
check "a policy can be linked and unlinked" bash -c "gpo setlink DC=corp,DC=example,DC=test \$ID && gpo getlink DC=corp,DC=example,DC=test | grep -q 'Desk rules'"

cat > /tmp/audit.py <<'PY'
import sys
from samba.credentials import MUST_USE_KERBEROS, Credentials
from samba.dcerpc import security
from samba.param import LoadParm
from samba.samba3 import libsmb_samba_internal as smb
from samba.samba3 import param
lp = param.get_context()
lp.load("/etc/samba/smb.conf")
c = Credentials()
c.guess(LoadParm())
c.set_username(sys.argv[2])
c.set_password(sys.argv[3])
c.set_kerberos_state(MUST_USE_KERBEROS)
conn = smb.Conn(sys.argv[1], "sysvol", lp, c)
print(conn.get_acl(sys.argv[4], security.SECINFO_DACL | security.SECINFO_SACL).as_sddl())
PY
check "everything that Detect Now compares can be read, and agrees" bash -c "python3 $(dirname "$0")/status_check.py $DOMAIN administrator '$PASSWORD' | tee /tmp/st; grep -q '3 policies' /tmp/st"
check "only an administrator may ask for the audit list" bash -c "python3 /tmp/audit.py $S administrator '$PASSWORD' '$P' | grep -q 'D:P' && python3 /tmp/audit.py $S ann New-Gum-Leaf-99 '$P' 2>&1 | grep -q 'required privilege'"

as ann New-Gum-Leaf-99
check "an ordinary user reads the policy" bash -c "smb \"cd \\\"$P\\\"; cd \$ID; get GPT.INI /tmp/g2\" && cmp /tmp/gpt /tmp/g2"
check "an ordinary user cannot change it" bash -c "echo x > /tmp/x; smb \"cd \\\"$P\\\"; cd \$ID; put /tmp/x GPT.INI\" | grep -q ACCESS_DENIED && smb \"cd \\\"$P\\\"; mkdir mine\" | grep -q ACCESS_DENIED"

as administrator "$PASSWORD"
check "the machine joins" bash -c "net ads join -U 'administrator%$PASSWORD' $K"
check "a member applies the policy with samba-gpupdate" bash -c "printf 'apply group policies = yes\n' >> /etc/samba/smb.conf; kinit -k 'CLIENT1\$' && timeout 90 samba-gpupdate --force --target=Computer -P -d1; grep -q 'Snowgum says hello' /etc/motd"

# Two policies in one place that contradict each other. The stored list says which wins, and what
# Bloodwood takes for the winner has to be what a member does.
stored() { ldapsearch -N -Q -LLL -o ldif-wrap=no -Y GSSAPI -H ldap://$S -b DC=corp,DC=example,DC=test -s base gPLink | sed -n 's/^gPLink: //p'; }
swap_links() { printf 'dn: DC=corp,DC=example,DC=test\nchangetype: modify\nreplace: gPLink\ngPLink: %s\n' "$1" | ldapmodify -N -Q -Y GSSAPI -H ldap://$S > /dev/null; }
# A failed update would leave the old message there, so it has to end the check.
applied() { : > /etc/motd; kinit -k 'CLIENT1$' && timeout 90 samba-gpupdate --force --target=Computer -P -d1 > /tmp/applied.log 2>&1 && cat /etc/motd > /tmp/motd; }
export -f stored swap_links applied
as administrator "$PASSWORD"
gpo create 'Rival rules' > /tmp/c2; RIVAL=$(grep -o '{[0-9A-F-]*}' /tmp/c2 | head -1); export RIVAL
gpo manage motd set "$RIVAL" 'Banksia says hello' > /dev/null
check "a new link loses against the one that is there" bash -c "gpo setlink DC=corp,DC=example,DC=test \$RIVAL > /dev/null && stored | tee /tmp/links | grep -qi \"\$RIVAL.*\$ID\" && applied && has -q 'Snowgum says hello' < /tmp/motd"
as administrator "$PASSWORD"
check "the last link in the stored list wins" bash -c "P='CN=Policies,CN=System,DC=corp,DC=example,DC=test'; swap_links \"[LDAP://CN=\$ID,\$P;0][LDAP://CN=\$RIVAL,\$P;0]\" && applied && has -q 'Banksia says hello' < /tmp/motd"
as administrator "$PASSWORD"
gpo del "$RIVAL" > /dev/null

# Security filtering: take Authenticated Users off the policy object and give ann full control.
as administrator "$PASSWORD"
DN="CN=$ID,CN=Policies,CN=System,DC=corp,DC=example,DC=test"; export DN
cat > /tmp/restrict.py <<'PY'
import sys
from samba.auth import system_session
from samba.credentials import Credentials, MUST_USE_KERBEROS
from samba.dcerpc import security
from samba.ndr import ndr_pack, ndr_unpack
from samba.param import LoadParm
from samba.samdb import SamDB
import ldb
lp = LoadParm(); lp.load_default()
c = Credentials(); c.guess(lp); c.set_username("administrator"); c.set_password(sys.argv[2]); c.set_kerberos_state(MUST_USE_KERBEROS)
db = SamDB(url="ldap://dc1.corp.example.test", credentials=c, lp=lp)
old = db.search(sys.argv[1], ldb.SCOPE_BASE, attrs=["nTSecurityDescriptor"], controls=["sd_flags:1:4"])[0]
sd = ndr_unpack(security.descriptor, old["nTSecurityDescriptor"][0])
ann = ndr_unpack(security.dom_sid, db.search("DC=corp,DC=example,DC=test", expression="(sAMAccountName=ann)", attrs=["objectSid"])[0]["objectSid"][0])
sd.dacl_del(security.dom_sid("S-1-5-11"))
a = security.ace(); a.type = 0; a.flags = 2; a.access_mask = 0x000f00ff; a.trustee = ann
sd.dacl_add(a)
m = ldb.Message(ldb.Dn(db, sys.argv[1])); m["sd"] = ldb.MessageElement(ndr_pack(sd), ldb.FLAG_MOD_REPLACE, "nTSecurityDescriptor")
db.modify(m, controls=["sd_flags:1:4"])
PY
check "an administrator changes who the policy covers" bash -c "for _ in 1 2 3; do python3 /tmp/restrict.py '$DN' '$PASSWORD' && exit 0; sleep 1; done; exit 1"
check "folder permissions follow a change to the policy object" bash -c "gpo aclcheck > /tmp/a && ! grep ERROR /tmp/a"
as bob Blue-Gum-Leaf-88
check "a user the policy no longer covers cannot read its files" bash -c "smb \"cd \\\"$P\\\"; cd \$ID; get GPT.INI /tmp/g3\" | grep -q ACCESS_DENIED; [ ! -s /tmp/g3 ]"
as ann New-Gum-Leaf-99
check "a user the policy was delegated to can edit its files" bash -c "smb \"cd \\\"$P\\\"; cd \$ID; put /tmp/x note.txt; ls\" | grep -q note.txt"
check "delegation of one policy does not reach another" bash -c "smb \"cd \\\"$P\\\"; cd {31B2F340-016D-11D2-945F-00C04FB984F9}; put /tmp/x note.txt\" | grep -q ACCESS_DENIED"
as administrator "$PASSWORD"
check "stricter permissions than the policy has are refused" bash -c "smb \"cd \\\"$P\\\"; ls\" > /dev/null; smbcacls //$S/sysvol \"$P\\\\\$ID\" $K -D 'ACL:CORP\\ann:ALLOWED/OI|CI/FULL' < /dev/null 2>&1 | grep -qiE 'denied|error'"
check "samba-tool deletes the policy" bash -c "gpo del \$ID && ! gpo listall | grep -q 'Desk rules'"
finish
