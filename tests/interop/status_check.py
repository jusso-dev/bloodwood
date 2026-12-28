"""Read everything that "Detect Now" in Group Policy Management compares between controllers.

Microsoft lists it as: the permissions, version and number of the policy objects in the directory,
and the permissions, version, number and hash of the policy files in SYSVOL.
Usage: status_check.py DOMAIN USER PASSWORD
"""
import hashlib
import sys
import ldb
from samba.auth import system_session
from samba.credentials import MUST_USE_KERBEROS, Credentials
from samba.dcerpc import security
from samba.ndr import ndr_unpack
from samba.param import LoadParm
from samba.samba3 import libsmb_samba_internal as smb
from samba.samba3 import param
from samba.samdb import SamDB

domain, user, password = sys.argv[1:4]
dc = "dc1." + domain
base = ",".join("DC=" + x for x in domain.split("."))
lp = LoadParm()
lp.load("/etc/samba/smb.conf")
c = Credentials()
c.guess(lp)
c.set_username(user)
c.set_password(password)
c.set_kerberos_state(MUST_USE_KERBEROS)
db = SamDB(url="ldap://" + dc, session_info=system_session(), credentials=c, lp=lp)

# How .NET's directory classes find the controllers of a domain.
found = db.search("CN=Sites,CN=Configuration," + base, ldb.SCOPE_SUBTREE,
                  f"(|(&(objectCategory=nTDSDSA)(options:1.2.840.113556.1.4.804:=1)(msDS-HasMasterNCs={base}))(objectCategory=server))",
                  ["distinguishedName", "dNSHostName", "objectCategory"])
assert sorted(str(x.dn).split(",")[0] for x in found) == ["CN=DC1", "CN=NTDS Settings"], [str(x.dn) for x in found]
cross = db.search("CN=Partitions,CN=Configuration," + base, ldb.SCOPE_ONELEVEL, f"(&(objectCategory=crossRef)(nCName={base}))", ["dnsRoot", "msDS-NC-Replica-Locations"])
assert len(cross) == 1 and str(cross[0]["dnsRoot"]) == domain

s3 = param.get_context()
s3.load("/etc/samba/smb.conf")
share = smb.Conn(dc, "sysvol", s3, c)
parts = security.SECINFO_OWNER | security.SECINFO_GROUP | security.SECINFO_DACL
top = domain + "\\Policies"


def walk(path):
    yield path, True
    for e in share.list(path):
        p = path + "\\" + e["name"]
        if e["attrib"] & 0x10:
            yield from walk(p)
        else:
            yield p, False


policies = db.search("CN=Policies,CN=System," + base, ldb.SCOPE_ONELEVEL, "(objectClass=groupPolicyContainer)",
                     ["cn", "versionNumber", "gPCFileSysPath", "nTSecurityDescriptor", "displayName", "whenChanged"], controls=["sd_flags:1:7"])
folders = [e["name"] for e in share.list(top) if e["name"].startswith("{")]
assert len(policies) >= 2 and sorted(f.upper() for f in folders) == sorted(str(p["cn"]).upper() for p in policies), folders
files = 0
for p in policies:
    sd = ndr_unpack(security.descriptor, p["nTSecurityDescriptor"][0])
    assert sd.owner_sid and sd.group_sid and sd.dacl
    root = top + "\\" + str(p["cn"])
    ini = share.loadfile(root + "\\GPT.INI").decode()
    version = [l.split("=")[1].strip() for l in ini.splitlines() if l.replace(" ", "").lower().startswith("version=")]
    assert version == [str(p["versionNumber"])], (version, p["versionNumber"])
    for path, is_folder in walk(root):
        for which in (parts, parts | security.SECINFO_SACL):
            a = share.get_acl(path, which)
            assert a.owner_sid and a.group_sid and a.dacl, path
        if not is_folder:
            files += 1
            print(hashlib.sha256(share.loadfile(path)).hexdigest()[:16], path)
print(len(policies), "policies,", files, "files")
