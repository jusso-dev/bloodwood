"""Netlogon rules, checked with Impacket: what must be refused, and what a sealed call returns.

Usage: netlogon_check.py DOMAIN COMPUTER SECRET   (a machine account that has a channel key)
Needs a Kerberos ticket for the CIFS service in KRB5CCNAME.
"""
import hashlib
import hmac
import struct
import sys
import time
from Cryptodome.Cipher import AES
from impacket.dcerpc.v5 import nrpc, transport
from impacket.dcerpc.v5.dtypes import NULL
from impacket.dcerpc.v5.rpcrt import DCERPCException, RPC_C_AUTHN_LEVEL_PKT_PRIVACY, RPC_C_AUTHN_LEVEL_PKT_INTEGRITY, RPC_C_AUTHN_NETLOGON


class Raw(bytes):
    """What Impacket's RPC layer expects a signature to look like."""
    getData = lambda self: bytes(self)


def cfb8(key, iv):
    return AES.new(key, AES.MODE_CFB, iv)


# Impacket's RPC layer drives only the RC4 form, and its AES signature does not run on Python 3.
# These follow MS-NRPC sections 3.3.4.2.1 and 3.3.4.2.2.
HEAD = bytes([0x13, 0, 0x1A, 0, 0xFF, 0xFF, 0, 0])
flip = lambda key: bytes(b ^ 0xF0 for b in key)
checksum = lambda key, confounder, data: hmac.new(key, HEAD + confounder + data, hashlib.sha256).digest()[:8]


def seal(data, confounder, number, key, aes=False):
    seq = struct.pack(">II", number & 0xFFFFFFFF, 0x80000000)
    total = checksum(key, confounder, data)
    c = cfb8(flip(key), seq * 2)
    hidden = c.encrypt(confounder)
    return c.encrypt(data), Raw(HEAD + cfb8(key, total * 2).encrypt(seq) + total + hidden + bytes(24))


def unseal(data, auth, key, aes=False):
    auth = bytes(auth)
    assert len(auth) == 56 and auth[:8] == HEAD, auth.hex()
    seq = cfb8(key, auth[16:24] * 2).decrypt(auth[8:16])
    c = cfb8(flip(key), seq * 2)
    confounder = c.decrypt(auth[24:32])
    plain = c.decrypt(data)
    assert checksum(key, confounder, plain) == auth[16:24], "the server's signature is wrong"
    return plain, confounder


nrpc.SEAL, nrpc.UNSEAL = seal, unseal

domain, computer, secret = sys.argv[1:4]
dc = "dc1." + domain
AES_FLAGS = 0x612FFFFF
fails = 0


def pipe():
    t = transport.DCERPCTransportFactory(r"ncacn_np:%s[\pipe\netlogon]" % dc)
    t.set_credentials("", "", domain)
    t.set_kerberos(True, dc)
    d = t.get_dce_rpc()
    # Opening hundreds of connections can outrun the port forwarder, which is not a refusal.
    for left in range(5, -1, -1):
        try:
            d.connect()
            return d
        except OSError:
            if not left:
                raise
            time.sleep(0.5)


def check(name, ok, detail=""):
    global fails
    print(("ok    " if ok else "FAIL  ") + name + ("" if ok else "  " + str(detail)))
    fails += not ok


def refused(call):
    try:
        call()
    except DCERPCException as e:  # a status, a fault or a rejected bind: an answer from the server
        return str(e) or repr(e)
    return None


def authenticate(challenge, key_of, flags=AES_FLAGS):
    d = pipe()
    d.bind(nrpc.MSRPC_UUID_NRPC)
    r = nrpc.hNetrServerReqChallenge(d, NULL, computer + "\x00", challenge)
    key = key_of(r["ServerChallenge"])
    cred = nrpc.ComputeNetlogonCredentialAES(challenge, key) if key else b"\0" * 8
    a = nrpc.hNetrServerAuthenticate3(d, NULL, computer + "$\x00", nrpc.NETLOGON_SECURE_CHANNEL_TYPE.WorkstationSecureChannel, computer + "\x00", cred, flags)
    return d, key, cred, a


good = lambda server: nrpc.ComputeSessionKeyAES(secret, b"12345678", server)

check("the right secret opens a channel", refused(lambda: authenticate(b"12345678", good)) is None, refused(lambda: authenticate(b"12345678", good)))
zero = [refused(lambda: authenticate(b"\0" * 8, lambda s: None)) for _ in range(300)]
check("300 Zerologon attempts are all refused", all(zero))
check("a zero challenge is refused even with the right key", refused(lambda: authenticate(b"\0" * 8, lambda s: nrpc.ComputeSessionKeyAES(secret, b"\0" * 8, s))))
check("a wrong secret is refused", refused(lambda: authenticate(b"12345678", lambda s: nrpc.ComputeSessionKeyAES("nope", b"12345678", s))))
check("a client without AES is refused", refused(lambda: authenticate(b"12345678", good, 0x602FFFFF)))

d, key, cred, _ = authenticate(b"12345678", good)


def authenticator(cred, key, stamp=10):
    v = (struct.unpack("<I", cred[:4])[0] + stamp) & 0xFFFFFFFF
    moved = struct.pack("<I", v) + cred[4:]
    a = nrpc.NETLOGON_AUTHENTICATOR()
    a["Credential"] = nrpc.ComputeNetlogonCredentialAES(moved, key)
    a["Timestamp"] = stamp
    return a, struct.pack("<I", (v + 1) & 0xFFFFFFFF) + cred[4:]


a, _ = authenticator(cred, key)
check("a call that is not sealed is refused", refused(lambda: nrpc.hNetrLogonGetCapabilities(d, dc + "\x00", computer + "\x00", a)))


def sealed(level):
    s = pipe()
    s.set_credentials(computer + "$", "", domain)
    s.set_auth_type(RPC_C_AUTHN_NETLOGON)
    s.set_auth_level(level)
    b = s.bind(nrpc.MSRPC_UUID_NRPC)
    s.set_session_key(key)
    return s


check("a channel that only signs is refused", refused(lambda: sealed(RPC_C_AUTHN_LEVEL_PKT_INTEGRITY)))
s = sealed(RPC_C_AUTHN_LEVEL_PKT_PRIVACY)
a, stored = authenticator(cred, key)
r = nrpc.hNetrLogonGetCapabilities(s, dc + "\x00", computer + "\x00", a)
check("a sealed call works, and the server proves itself", bytes(r["ReturnAuthenticator"]["Credential"]) == nrpc.ComputeNetlogonCredentialAES(stored, key))
check("the same authenticator does not work twice", refused(lambda: nrpc.hNetrLogonGetCapabilities(s, dc + "\x00", computer + "\x00", a)))

a, stored = authenticator(stored, key)
try:
    # This Impacket knows only the first form of the answer, so ask, and look at the bytes.
    q = nrpc.NetrLogonGetCapabilities()
    q["ServerName"], q["ComputerName"], q["Authenticator"], q["QueryLevel"] = dc + "\x00", computer + "\x00", a, 2
    q["ReturnAuthenticator"]["Credential"], q["ReturnAuthenticator"]["Timestamp"] = b"\0" * 8, 0
    s.call(q.opnum, q)
    raw = s.recv()
    asked = struct.unpack("<II", raw[12:20])
except Exception as e:
    asked = repr(e)
check("the server repeats what the client first asked for", asked == (2, AES_FLAGS), asked)
a, stored = authenticator(stored, key)
q = nrpc.NetrLogonGetDomainInfo()
q["ServerName"] = dc + "\x00"
q["ComputerName"] = computer + "\x00"
q["Authenticator"] = a
q["ReturnAuthenticator"]["Credential"] = b"\0" * 8
q["ReturnAuthenticator"]["Timestamp"] = 0
q["Level"] = 1
q["WkstaBuffer"]["tag"] = 1
w = q["WkstaBuffer"]["WorkstationInfo"]
for n in ("DnsHostName", "SiteName", "Dummy1", "Dummy2", "Dummy3", "Dummy4"):
    w[n] = NULL
w["LsaPolicy"]["LsaPolicySize"] = 0
w["LsaPolicy"]["LsaPolicy"] = NULL
r = s.request(q)
info = r["DomBuffer"]["DomainInfo"]
check("domain information names the domain", info["PrimaryDomain"]["DomainName"] == "CORP" and info["PrimaryDomain"]["DnsDomainName"].rstrip(".") == domain and info["TrustedDomainCount"] == 1)
print(fails, "failed")
sys.exit(fails > 0)
