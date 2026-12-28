"""Impacket gets a TGT, then reads users with its own LDAP client.

Its TGS requests leave out the checksum that RFC 4120 section 5.5.1 needs, and Bloodwood refuses
them. The LDAP ticket therefore comes from the credential cache, where MIT kvno put it.
"""
import sys
from impacket.krb5 import constants
from impacket.krb5.kerberosv5 import getKerberosTGT
from impacket.krb5.types import Principal
from impacket.ldap import ldap, ldapasn1

domain, user, password = sys.argv[1:4]
client = Principal(user, type=constants.PrincipalNameType.NT_PRINCIPAL.value)
tgt, _, _, _ = getKerberosTGT(client, password, domain, b"", b"", kdcHost="127.0.0.1")
print("ticket:", len(tgt), "bytes")
base = ",".join("dc=" + p for p in domain.split("."))
conn = ldap.LDAPConnection(f"ldaps://dc1.{domain}", base, "127.0.0.1")
conn.kerberosLogin(user, "", domain, kdcHost="127.0.0.1", useCache=True)
names = []
for item in conn.search(searchFilter="(sAMAccountType=805306368)", attributes=["sAMAccountName"]):
    if isinstance(item, ldapasn1.SearchResultEntry):
        names.append(str(item["attributes"][0]["vals"][0]))
print("users:", names)
assert "krbtgt" in names and "ann" in names
