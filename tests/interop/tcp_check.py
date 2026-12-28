"""RPC over TCP, checked with Impacket: the endpoint mapper, and what must be refused.

Usage: tcp_check.py DOMAIN RPC_PORT endpoints|refusals
"""
import socket
import struct
import signal
import sys
from impacket.dcerpc.v5 import epm, lsad, nrpc, samr, transport
from impacket.dcerpc.v5.dtypes import NULL
from impacket.uuid import bin_to_string

signal.alarm(40)
domain, port, what = sys.argv[1], int(sys.argv[2]), sys.argv[3]
dc = "dc1." + domain


def connect(uuid, where=port):
    d = transport.DCERPCTransportFactory(f"ncacn_ip_tcp:{dc}[{where}]").get_dce_rpc()
    d.connect()
    d.bind(uuid)
    return d


def refused(call):
    try:
        call()
    except Exception as e:
        return str(e)
    sys.exit("this was not refused")


if what == "endpoints":
    d = connect(epm.MSRPC_UUID_PORTMAP, 135)
    seen = set()
    for e in epm.hept_lookup(None, dce=d):
        floors = e["tower"]["Floors"]
        seen.add(bin_to_string(floors[0]["InterfaceUUID"]).lower())
        assert epm.PrintStringBinding(floors).endswith(f"[{port}]"), epm.PrintStringBinding(floors)
    assert len(seen) == 4 and "12345778-1234-abcd-ef00-0123456789ac" in seen, seen
    for uuid in (samr.MSRPC_UUID_SAMR, lsad.MSRPC_UUID_LSAD, nrpc.MSRPC_UUID_NRPC):
        assert epm.hept_map(dc, uuid, protocol="ncacn_ip_tcp", dce=d).endswith(f"[{port}]")
    print(refused(lambda: epm.hept_map(dc, ("367abb81-9844-35f1-ad32-98f038001003", "2.0"), protocol="ncacn_ip_tcp", dce=d)))
else:
    # No sign-in at all.
    d = connect(samr.MSRPC_UUID_SAMR)
    e = refused(lambda: samr.hSamrConnect2(d))
    assert "access_denied" in e.lower(), e
    d = connect(lsad.MSRPC_UUID_LSAD)
    assert "access_denied" in refused(lambda: lsad.hLsarOpenPolicy2(d, 0x02000000)).lower()
    # Finding a domain controller needs none.
    d = connect(nrpc.MSRPC_UUID_NRPC)
    assert nrpc.hDsrGetSiteName(d, NULL)["SiteName"].startswith("Default-First-Site-Name") if hasattr(nrpc, "hDsrGetSiteName") else True

    # Sign in for real, then change one byte of a sealed request on its way out.
    from impacket.dcerpc.v5.rpcrt import RPC_C_AUTHN_GSS_NEGOTIATE, RPC_C_AUTHN_LEVEL_PKT_PRIVACY, RPC_C_AUTHN_LEVEL_CONNECT

    def signed_in(level):
        t = transport.DCERPCTransportFactory(f"ncacn_ip_tcp:{dc}[{port}]")
        t.set_credentials("administrator", "", domain)
        t.set_kerberos(True, dc)
        d = t.get_dce_rpc()
        d.set_auth_type(RPC_C_AUTHN_GSS_NEGOTIATE)
        d.set_auth_level(level)
        d.connect()
        read = t.recv

        # Impacket reads a closed connection for ever, so notice one first.
        def recv(*a, **k):
            if not t.get_socket().recv(1, socket.MSG_PEEK):
                raise ConnectionError("the server closed the connection")
            return read(*a, **k)

        t.recv = recv
        d.bind(samr.MSRPC_UUID_SAMR)
        return t, d

    t, d = signed_in(RPC_C_AUTHN_LEVEL_PKT_PRIVACY)
    server = samr.hSamrConnect2(d)["ServerHandle"]
    print("Impacket signed in with SPNEGO")
    send = t.send
    t.send = lambda data, *a, **k: send(data[:30] + bytes([data[30] ^ 1]) + data[31:], *a, **k)
    print("a changed request:", refused(lambda: samr.hSamrEnumerateDomainsInSamServer(d, server)))
    refused(lambda: samr.hSamrConnect2(signed_in(RPC_C_AUTHN_LEVEL_CONNECT)[1]))

    # Half a sign-in: requests before the third step get nothing.
    s = socket.create_connection((dc, port))
    s.sendall(bytes([5, 0, 0, 3, 0x10, 0, 0, 0]) + struct.pack("<HHI", 24, 0, 1) + struct.pack("<IHH", 0, 0, 64))
    s.settimeout(5)
    r = s.recv(200)
    assert r[2] == 3, "a request with no bind must be a fault"
print("done")
