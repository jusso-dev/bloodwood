"""Calls that Windows makes when it joins, finds SYSVOL and edits policies, made with Impacket.

Usage: windows_check.py DOMAIN   with a Kerberos ticket for the CIFS service in KRB5CCNAME.
"""
import struct
import sys
from impacket.dcerpc.v5 import drsuapi, rrp, transport
from impacket.dcerpc.v5.dtypes import NULL
from impacket.smbconnection import SMBConnection

domain = sys.argv[1]
dc = "dc1." + domain


def connect(pipe, uuid):
    t = transport.DCERPCTransportFactory(r"ncacn_np:%s[\pipe\%s]" % (dc, pipe))
    t.set_credentials("", "", domain)
    t.set_kerberos(True, dc)
    d = t.get_dce_rpc()
    d.connect()
    d.bind(uuid)
    return d


# DRSUAPI: names in one format, answers in another.
d = connect("lsass", drsuapi.MSRPC_UUID_DRSUAPI)
q = drsuapi.DRSBind()
q["puuidClientDsa"] = drsuapi.NTDSAPI_CLIENT_GUID
e = drsuapi.DRS_EXTENSIONS_INT()
e["cb"], e["dwFlags"], e["SiteObjGuid"], e["Pid"], e["dwReplEpoch"], e["dwFlagsExt"], e["ConfigObjGUID"], e["dwExtCaps"] = len(e), 0, drsuapi.NULLGUID, 0, 0, 0, drsuapi.NULLGUID, 0
q["pextClient"]["cb"], q["pextClient"]["rgb"] = len(e), list(e.getData())
handle = d.request(q)["phDrs"]


def crack(offered, desired, name):
    r = drsuapi.hDRSCrackNames(d, handle, 0, offered, desired, (name,))
    i = r["pmsgOut"]["V1"]["pResult"]["rItems"][0]
    return i["status"], i["pName"][:-1] if i["status"] == 0 else None


F = drsuapi.DS_NAME_FORMAT
base = ",".join("DC=" + x for x in domain.split("."))
assert crack(F.DS_NT4_ACCOUNT_NAME, F.DS_FQDN_1779_NAME, "CORP\\ann") == (0, "CN=Ann Lee,CN=Users," + base)
assert crack(F.DS_FQDN_1779_NAME, F.DS_NT4_ACCOUNT_NAME, "CN=Ann Lee,CN=Users," + base) == (0, "CORP\\ann")
assert crack(F.DS_FQDN_1779_NAME, F.DS_CANONICAL_NAME, "CN=Ann Lee,CN=Users," + base) == (0, domain + "/Users/Ann Lee")
assert crack(F.DS_NT4_ACCOUNT_NAME, F.DS_FQDN_1779_NAME, "CORP\\nobody")[0] == 2

# The registry values that policy tools look at, and nothing else.
d = connect("winreg", rrp.MSRPC_UUID_RRP)
root = rrp.hOpenLocalMachine(d)["phKey"]
key = rrp.hBaseRegOpenKey(d, root, "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion")["phkResult"]
assert rrp.hBaseRegQueryValue(d, key, "ProductName")[1].rstrip("\0") == "Bloodwood"
for path in ("SAM", "SECURITY\\Policy"):
    try:
        rrp.hBaseRegOpenKey(d, root, path)
        sys.exit(path + " can be opened")
    except rrp.DCERPCSessionError as x:
        assert x.get_error_code() == 2, x

# Referrals: the domain's name leads to this server.
c = SMBConnection(dc, dc)
c.kerberosLogin("administrator", "", domain, useCache=True, kdcHost=dc)
tree = c.connectTree("IPC$")


def refer(path):
    ask = struct.pack("<H", 4) + (path + "\0").encode("utf-16le")
    return c._SMBConnection.ioctl(tree, None, 0x00060194, flags=1, inputBlob=ask, maxOutputResponse=8192)


r = refer("\\" + domain + "\\SYSVOL")
used, count, flags, version = struct.unpack("<HHIH", r[:10])
at = 8 + struct.unpack("<H", r[24:26])[0]
target = r[at:].decode("utf-16le").split("\0")[0]
assert (count, version, target.lower()) == (1, 3, f"\\{dc}\\sysvol"), (count, version, target)
assert used == len(("\\" + domain + "\\SYSVOL").encode("utf-16le"))
assert dc in refer("\\" + domain).decode("utf-16le", "ignore")
try:
    refer("\\" + domain + "\\other")
    sys.exit("a share that does not exist was referred")
except Exception as x:
    assert "NOT_FOUND" in str(x) or "0xc0000225" in str(x).lower(), x
print("all calls answered")
