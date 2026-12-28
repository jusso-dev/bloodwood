"""RPC calls that Samba's command line tools do not reach or cannot show, read with Impacket.

Usage: rpc_check.py DOMAIN   with a Kerberos ticket for the CIFS service in KRB5CCNAME.
"""
import sys
from impacket.dcerpc.v5 import samr, srvs, transport, wkst
from impacket.dcerpc.v5.dtypes import NULL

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


text = lambda s: s.rstrip("\x00")
d = connect("wkssvc", wkst.MSRPC_UUID_WKST)
info = wkst.hNetrWkstaGetInfo(d, 100)["WkstaInfo"]["WkstaInfo100"]
assert text(info["wki100_computername"]) == "DC1" and text(info["wki100_langroup"]) == "CORP"

d = connect("srvsvc", srvs.MSRPC_UUID_SRVS)
share = srvs.hNetrShareGetInfo(d, "sysvol\x00", 1)["InfoStruct"]["ShareInfo1"]
assert text(share["shi1_netname"]) == "SYSVOL" and share["shi1_type"] == 0
try:
    srvs.hNetrShareGetInfo(d, "nothing\x00", 1)
    sys.exit("a share that does not exist was described")
except srvs.DCERPCSessionError as e:
    assert e.get_error_code() == 2310, e

d = connect("samr", samr.MSRPC_UUID_SAMR)
server = samr.hSamrConnect2(d)["ServerHandle"]
sid = samr.hSamrLookupDomainInSamServer(d, server, "Builtin")["DomainId"]
builtin = samr.hSamrOpenDomain(d, server, domainId=sid)["DomainHandle"]
alias = samr.hSamrOpenAlias(d, builtin, aliasId=544)["AliasHandle"]
for level, arm in ((samr.ALIAS_INFORMATION_CLASS.AliasGeneralInformation, "General"), (samr.ALIAS_INFORMATION_CLASS.AliasNameInformation, "Name"), (samr.ALIAS_INFORMATION_CLASS.AliasAdminCommentInformation, "AdminComment")):
    r = samr.hSamrQueryInformationAlias(d, alias, level)["Buffer"]
    if arm == "General":
        assert r[arm]["Name"] == "Administrators" and r[arm]["MemberCount"] == 3 and r[arm]["AdminComment"] == ""
    elif arm == "Name":
        assert r[arm]["Name"] == "Administrators"
    else:
        assert r[arm]["AdminComment"] == ""
corp = samr.hSamrLookupDomainInSamServer(d, server, "CORP")["DomainId"]
home = samr.hSamrOpenDomain(d, server, domainId=corp)["DomainHandle"]
D = samr.DOMAIN_INFORMATION_CLASS
for level in (D.DomainPasswordInformation, D.DomainGeneralInformation, D.DomainLogoffInformation, D.DomainOemInformation, D.DomainNameInformation, D.DomainReplicationInformation,
              D.DomainServerRoleInformation, D.DomainModifiedInformation, D.DomainStateInformation, D.DomainLockoutInformation, D.DomainModifiedInformation2):
    r = samr.hSamrQueryInformationDomain2(d, home, level)["Buffer"]
    if level == D.DomainPasswordInformation:
        assert r["Password"]["MinPasswordLength"] == 14 and r["Password"]["PasswordHistoryLength"] == 24
    if level == D.DomainLockoutInformation:
        assert r["Lockout"]["LockoutThreshold"] == 10 and r["Lockout"]["LockoutDuration"] == -15 * 60 * 10**7, r.dump()
U = samr.USER_INFORMATION_CLASS
user = samr.hSamrOpenUser(d, home, userId=500)["UserHandle"]
for level in (U.UserGeneralInformation, U.UserNameInformation, U.UserAccountNameInformation, U.UserFullNameInformation, U.UserPrimaryGroupInformation, U.UserAdminCommentInformation,
              U.UserControlInformation, U.UserExpiresInformation, U.UserAllInformation):
    r = samr.hSamrQueryInformationUser2(d, user, level)["Buffer"]
    if level == U.UserAllInformation:
        assert r["All"]["UserName"] == "Administrator" and r["All"]["NtPasswordPresent"] == 0 and not r["All"]["NtOwfPassword"]["Buffer"]
print("all calls decoded")
