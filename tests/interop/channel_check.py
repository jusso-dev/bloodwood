"""The secure channel that rests on Kerberos (NetrServerAuthenticateKerberos), checked with Impacket.

Usage: channel_check.py DOMAIN RPC_PORT ACCOUNT open|refused [COMPUTER]
Signs in with the ticket in KRB5CCNAME, then asks for a channel for ACCOUNT. With "open" the call
must work when sealed, and must not work when only signed or when there is no sign-in.
"""
import os
import signal
import struct
import sys
from impacket.dcerpc.v5 import nrpc, transport
from impacket.krb5 import gssapi
from impacket.krb5.ccache import CCache
from impacket.dcerpc.v5.rpcrt import DCERPCException, RPC_C_AUTHN_GSS_NEGOTIATE, RPC_C_AUTHN_LEVEL_PKT_INTEGRITY, RPC_C_AUTHN_LEVEL_PKT_PRIVACY



class Joined(bytes):
    """Impacket pads what it signs with text, which Python 3 cannot add to bytes."""
    def __add__(self, other):
        return bytes(self) + (other.encode() if isinstance(other, str) else other)


mic = gssapi.GSSAPI_AES.GSS_GetMIC
gssapi.GSSAPI_AES.GSS_GetMIC = lambda self, key, data, *a, **k: mic(self, key, Joined(data), *a, **k)

signal.alarm(40)
domain, port, account, wanted = sys.argv[1:5]
computer = sys.argv[5] if len(sys.argv) > 5 else account.rstrip("$")
dc = "dc1." + domain
# The name inside the sign-in has to be the one on the ticket.
me = CCache.loadFile(os.environ["KRB5CCNAME"]).principal.components[0]["data"].decode()
FLAGS = 0xE12FFFFF


def wide(s):
    n = len(s) + 1
    return struct.pack("<III", n, 0, n) + (s + "\0").encode("utf-16le")


def padded(b):
    return b + bytes(-len(b) % 4)


def ask(level):
    t = transport.DCERPCTransportFactory(f"ncacn_ip_tcp:{dc}[{port}]")
    if level:
        t.set_credentials(me, "", domain)
        t.set_kerberos(True, dc)
        d = t.get_dce_rpc()
        d.set_auth_type(RPC_C_AUTHN_GSS_NEGOTIATE)
        d.set_auth_level(level)
    else:
        d = t.get_dce_rpc()
    d.connect()
    d.bind(nrpc.MSRPC_UUID_NRPC)
    kind = struct.pack("<H", 2)  # a workstation
    d.call(59, struct.pack("<I", 0) + padded(wide(account) + kind) + padded(wide(computer)) + struct.pack("<I", FLAGS))
    return struct.unpack("<III", d.recv()[:12])


sealed = ask(RPC_C_AUTHN_LEVEL_PKT_PRIVACY)
print("sealed:", [hex(x) for x in sealed])
if wanted == "refused":
    assert sealed[2] in (0xC0000022, 0xC00000BB) and sealed[1] == 0, "this was not refused"
else:
    flags, rid, status = sealed
    assert status == 0 and rid >= 1000 and flags & 0x80000000, "the channel did not open"
    for level in (RPC_C_AUTHN_LEVEL_PKT_INTEGRITY, None):
        try:
            r = ask(level)
            print("level", level, [hex(x) for x in r])
            assert r[2] == 0xC0000022, "this was not refused"
        except DCERPCException as e:
            assert "access_denied" in str(e), e
print("done")
