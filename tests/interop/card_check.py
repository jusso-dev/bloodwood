"""Send Kerberos sign-ins with certificates that a proper client would never send.

    card_check.py PORT USER FOLDER GOOD OLD OTHER

FOLDER holds NAME.pem and NAME.key files: GOOD is USER's certificate, OLD is one that has run out, and
OTHER has a key of its own. The signatures come from the openssl command, named by SSL.
"""
import hashlib
import os
import socket
import struct
import subprocess
import sys
import time

port, user, folder, good, old, other = int(sys.argv[1]), *sys.argv[2:]
SSL = os.environ.get("SSL", "openssl")
REALM = "CORP.EXAMPLE.TEST"


def tlv(tag, *parts):
    body = b"".join(parts)
    n = len(body)
    size = bytes([n]) if n < 128 else bytes([0x80 | (n.bit_length() + 7) // 8]) + n.to_bytes((n.bit_length() + 7) // 8, "big")
    return bytes([tag]) + size + body


def ctx(n, *parts):
    return tlv(0xA0 | n, *parts)


def seq(*parts):
    return tlv(0x30, *parts)


def num(v):
    return tlv(2, v.to_bytes(v.bit_length() // 8 + 1, "big"))


def octets(b):
    return tlv(4, b)


def oid(dotted):
    a = [int(x) for x in dotted.split(".")]
    out = bytes([a[0] * 40 + a[1]])
    for v in a[2:]:
        part = [v & 127]
        while v > 127:
            v >>= 7
            part.insert(0, 128 | v & 127)
        out += bytes(part)
    return tlv(6, out)


def when(t):
    return tlv(0x18, time.strftime("%Y%m%d%H%M%SZ", time.gmtime(t)).encode())


def name(kind, *parts):
    return seq(ctx(0, num(kind)), ctx(1, seq(*[tlv(0x1B, p.encode()) for p in parts])))


def bits(b):
    return tlv(3, b"\0", b)


now = time.time()
body = seq(
    ctx(0, tlv(3, b"\0\x40\x81\0\x10")),
    ctx(1, name(1, user)),
    ctx(2, tlv(0x1B, REALM.encode())),
    ctx(3, name(2, "krbtgt", REALM)),
    ctx(5, when(now + 36000)),
    ctx(7, num(77)),
    ctx(8, seq(num(18), num(17))),
)
P256 = seq(oid("1.2.840.10045.2.1"), oid("1.2.840.10045.3.1.7"))
POINT = bytes.fromhex(
    "046b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c2964fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5"
)
GROUP2 = int(
    "FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245"
    "E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7EDEE386BFB5A899FA5AE9F24117C4B1FE649286651ECE65381FFFFFFFFFFFFFFFF",
    16,
)


def half(algorithm=P256, value=POINT):
    return ctx(1, seq(algorithm, bits(value)))


SHA1 = object()


def pack(t=now, checksum=SHA1, more=b"", share=None, kdfs=b""):
    if checksum is SHA1:
        checksum = hashlib.sha1(body).digest()
    return seq(
        ctx(0, seq(ctx(0, num(5)), ctx(1, when(t)), ctx(2, num(9)), ctx(3, octets(checksum)) if checksum else b"", more)),
        half() if share is None else share,
        kdfs,
    )


def sign(content, cert=good, key=None, digest="sha256", kind="1.3.6.1.5.2.3.1", more=()):
    path = os.path.join(folder, "content")
    with open(path, "wb") as f:
        f.write(content)
    who = ["-signer", f"{folder}/{cert}.pem", "-inkey", f"{folder}/{key or cert}.key"]
    out = subprocess.run(
        [SSL, "cms", "-sign", "-binary", "-nodetach", "-nosmimecap", "-in", path, "-outform", "DER", "-md", digest, "-econtent_type", kind, *who, *more],
        capture_output=True,
    )
    if out.returncode:
        sys.exit(out.stderr.decode())
    return out.stdout


def ask(cms):
    """The error code of the answer, or 0 for a ticket."""
    padata = seq(seq(ctx(1, num(16)), ctx(2, octets(seq(tlv(0x80, cms))))))
    message = tlv(0x6A, seq(ctx(1, num(5)), ctx(2, num(10)), ctx(3, padata), ctx(4, body)))
    with socket.create_connection(("127.0.0.1", port), timeout=20) as s:
        s.sendall(struct.pack(">I", len(message)) + message)
        data = b""
        while len(data) < 4 or len(data) < 4 + struct.unpack(">I", data[:4])[0]:
            got = s.recv(65536)
            if not got:
                return "no answer"
            data += got
    if data[4] == 0x6B:
        return 0
    at = data.index(b"\xa6\x03\x02\x01")
    return data[at + 4]


def changed(cms, old_bytes, new_bytes):
    assert cms.count(old_bytes) == 1, "nothing to change"
    return cms.replace(old_bytes, new_bytes)


def another_key(cert, key):
    """Sign with `key` and claim to be `cert`: OpenSSL does not allow it, so swap the signature in."""
    content = pack()
    mine, theirs = sign(content, cert, more=("-nocerts",)), sign(content, key, more=("-nocerts",))
    whole = sign(content, cert)
    # Everything up to the signature, which comes last, and a signature of the same kind of key.
    a, b = signature(mine), signature(theirs)
    del a
    return replace_signature(whole, b)


def elements(data):
    at, out = 0, []
    while at < len(data):
        n, h = data[at + 1], 2
        if n & 0x80:
            k = n & 0x7F
            n, h = int.from_bytes(data[at + 2 : at + 2 + k], "big"), 2 + k
        out.append((data[at], data[at + h : at + h + n]))
        at += h + n
    return out


def signature(cms):
    signed = elements(elements(elements(elements(cms)[0][1])[1][1])[0][1])
    return elements(elements(signed[-1][1])[0][1])[-1][1]


def replace_signature(cms, value):
    info = elements(elements(cms)[0][1])
    signed = elements(elements(info[1][1])[0][1])
    signer = elements(elements(signed[-1][1])[0][1])
    signer[-1] = (4, value)
    signed[-1] = (0x31, seq(*[tlv(*x) for x in signer]))
    return seq(tlv(*info[0]), ctx(0, seq(*[tlv(*x) for x in signed])))


def repeated(cms, copies):
    """Say the digest again and again. A server that works it out each time has a lot to do."""
    info = elements(elements(cms)[0][1])
    signed = elements(elements(info[1][1])[0][1])
    signer = elements(elements(signed[-1][1])[0][1])
    at = next(i for i, x in enumerate(signer) if x[0] == 0xA0)
    digest = next(tlv(*x) for x in elements(signer[at][1]) if b"\x2a\x86\x48\x86\xf7\x0d\x01\x09\x04" in x[1])
    signer[at] = (0xA0, signer[at][1] + digest * copies)
    signed[-1] = (0x31, seq(*[tlv(*x) for x in signer]))
    return seq(tlv(*info[0]), ctx(0, seq(*[tlv(*x) for x in signed])))


sha256 = seq(oid("2.16.840.1.101.3.4.2.1"))
better = lambda sum_, alg=sha256: ctx(5, seq(ctx(0, octets(sum_)), ctx(1, alg)))
kdf = lambda *ids: ctx(4, seq(*[seq(ctx(0, oid(i))) for i in ids]))
dh = lambda p, y: half(seq(oid("1.2.840.10046.2.1"), seq(num(p), num(2), num((p - 1) // 2))), num(y))
fine = pack()
cases = [
    ("a proper request", 0, sign(fine)),
    ("the same without a choice of KDF or with one that is known", 0, sign(pack(kdfs=kdf("1.3.6.1.5.2.3.6.1", "1.3.6.1.5.2.3.6.4")))),
    ("a certificate that has run out", 71, sign(fine, old)),
    ("somebody else's signature under the certificate", 64, another_key(good, other)),
    ("a signature with one byte changed", 64, replace_signature(sign(fine), signature(sign(fine))[:-1] + bytes([signature(sign(fine))[-1] ^ 1]))),
    ("content that was changed after signing", 64, changed(sign(fine), hashlib.sha1(body).digest(), bytes(20))),
    ("a signature for another request", 41, sign(pack(checksum=hashlib.sha1(body + b"x").digest()))),
    ("a signature that covers no request", 79, sign(pack(checksum=None))),
    ("a better checksum that is wrong", 41, sign(pack(more=better(bytes(32))))),
    ("a better checksum that is right", 0, sign(pack(more=better(hashlib.sha256(body).digest())))),
    ("SHA-1 said twice, as MS-PKCA allows", 0, sign(pack(more=better(hashlib.sha1(body).digest(), seq(oid("1.3.14.3.2.26")))))),
    ("the digest said twice", 64, repeated(sign(fine), 1)),
    ("a small message with the digest 1,000 times", 64, repeated(sign(fine), 1000)),
    ("a large message with the digest 10,000 times", 24, repeated(sign(pack(kdfs=ctx(2, bytes(500000)))), 10000)),
    ("a better checksum with an unknown hash", 80, sign(pack(more=better(hashlib.md5(body).digest(), seq(oid("1.2.840.113549.2.5")))))),
    ("a signature from an hour ago", 37, sign(pack(t=now - 3600))),
    ("a signature for the future", 37, sign(pack(t=now + 3600))),
    ("a made-up freshness token", 90, sign(pack(more=ctx(4, octets(struct.pack(">Q", int(now)) + bytes(12)))))),
    ("an empty freshness token", 90, sign(pack(more=ctx(4, octets(b""))))),
    ("a SHA-1 signature", 80, sign(fine, digest="sha1")),
    ("no signed attributes", 24, sign(fine, more=("-noattr",))),
    ("other content than a sign-in", 24, sign(fine, kind="1.3.6.1.5.2.3.2")),
    ("no certificate", 62, sign(fine, more=("-nocerts",))),
    ("no half of a key", 81, sign(pack(share=b""))),
    ("the 1024-bit group", 65, sign(pack(share=dh(GROUP2, 4)))),
    ("a point that is not on the curve", 65, sign(pack(share=half(value=POINT[:-1] + bytes([POINT[-1] ^ 1]))))),
    ("another curve", 65, sign(pack(share=half(seq(oid("1.2.840.10045.2.1"), oid("1.3.132.0.34")), bytes([4]) + bytes(96))))),
    ("only an unknown KDF", 100, sign(pack(kdfs=kdf("1.3.6.1.5.2.3.6.1")))),
    ("an empty message", 24, b""),
    ("half a message", 24, sign(fine)[:200]),
]
bad = 0
for what, want, cms in cases:
    started = time.monotonic()
    got = ask(cms)
    if time.monotonic() - started > 5:
        got = f"{got} after {time.monotonic() - started:.0f} s"
    if got != want:
        bad += 1
    print(f"{'ok  ' if got == want else 'BAD '} {what}: {got}" + ("" if got == want else f", not {want}"))
sys.exit(1 if bad else 0)
