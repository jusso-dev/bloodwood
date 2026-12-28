"""What the directory replication interface says about domain controllers, checked with Impacket.

Usage: controllers_check.py DOMAIN RPC_PORT USER    (needs a ticket for the host service)
"""
import signal
import sys
from impacket.dcerpc.v5 import drsuapi, transport
from impacket.dcerpc.v5.rpcrt import DCERPCException, RPC_C_AUTHN_GSS_NEGOTIATE, RPC_C_AUTHN_LEVEL_PKT_PRIVACY

signal.alarm(40)
domain, port, user = sys.argv[1], int(sys.argv[2]), sys.argv[3]
dc = "dc1." + domain
base = ",".join("DC=" + x for x in domain.split("."))
site = "CN=Default-First-Site-Name,CN=Sites,CN=Configuration," + base
server = "CN=DC1,CN=Servers," + site
dsa = "CN=NTDS Settings," + server

t = transport.DCERPCTransportFactory(f"ncacn_ip_tcp:{dc}[{port}]")
t.set_credentials(user, "", domain)
t.set_kerberos(True, dc)
d = t.get_dce_rpc()
d.set_auth_type(RPC_C_AUTHN_GSS_NEGOTIATE)
d.set_auth_level(RPC_C_AUTHN_LEVEL_PKT_PRIVACY)
d.connect()
d.bind(drsuapi.MSRPC_UUID_DRSUAPI)
q = drsuapi.DRSBind()
q["puuidClientDsa"] = drsuapi.NTDSAPI_CLIENT_GUID
e = drsuapi.DRS_EXTENSIONS_INT()
e["cb"] = len(e)
e["dwFlags"] = drsuapi.DRS_EXT_GETCHGREQ_V6
q["pextClient"]["cb"] = len(e)
q["pextClient"]["rgb"] = list(e.getData())
handle = d.request(q)["phDrs"]
text = lambda s: str(s).rstrip("\x00")

for name in (domain, "CORP"):
    for level in (1, 2, 3):
        r = drsuapi.hDRSDomainControllerInfo(d, handle, name, level)
        rows = r["pmsgOut"][f"V{level}"]["rItems"]
        assert r["pdwOutVersion"] == level and len(rows) == 1, (level, len(rows))
        x = rows[0]
        assert text(x["NetbiosName"]) == "DC1" and text(x["DnsHostName"]) == dc and text(x["SiteName"]) == "Default-First-Site-Name"
        assert text(x["ComputerObjectName"]) == "CN=DC1,OU=Domain Controllers," + base and text(x["ServerObjectName"]) == server
        assert x["fIsPdc"] == 1 and x["fDsEnabled"] == 1
        if level > 1:
            assert text(x["NtdsDsaObjectName"]) == dsa and text(x["SiteObjectName"]) == site and x["fIsGc"] == 1
            assert any(x["NtdsDsaObjectGuid"]) and x["NtdsDsaObjectGuid"] != x["ServerObjectGuid"]
        if level == 3:
            assert x["fIsRodc"] == 0
for name, level in (("OTHER", 3), (domain, 9)):
    try:
        drsuapi.hDRSDomainControllerInfo(d, handle, name, level)
        sys.exit(f"{name} at level {level} was not refused")
    except (DCERPCException, Exception) as e:
        print("refused:", str(e)[:80])


def names(kind, *of):
    r = drsuapi.hDRSCrackNames(d, handle, 0, kind, drsuapi.DS_NAME_FORMAT.DS_FQDN_1779_NAME, list(of) or [""])
    return [(text(x["pName"]), text(x["pDomain"])) for x in r["pmsgOut"]["V1"]["pResult"]["rItems"]]


first = lambda rows: [x[0] for x in rows]
assert first(names(drsuapi.DS_LIST_ROLES)) == [dsa] * 5
assert first(names(drsuapi.DS_LIST_SITES)) == [site]
assert first(names(drsuapi.DS_LIST_SERVERS_IN_SITE, site)) == [server]
assert first(names(drsuapi.DS_LIST_SERVERS_WITH_DCS_IN_SITE, site)) == [server]
assert first(names(drsuapi.DS_LIST_SERVERS_FOR_DOMAIN_IN_SITE, base, site)) == [server]
assert first(names(drsuapi.DS_LIST_DOMAINS_IN_SITE, site)) == [base] == first(names(drsuapi.DS_LIST_DOMAINS))
assert base in first(names(drsuapi.DS_LIST_NCS)) and len(names(drsuapi.DS_LIST_NCS)) >= 5
assert first(names(drsuapi.DS_LIST_INFO_FOR_SERVER, server)) == [dsa, dc, "CN=DC1,OU=Domain Controllers," + base]
assert names(drsuapi.DS_LIST_GLOBAL_CATALOG_SERVERS) == [("Default-First-Site-Name", dc)]
print("done")
