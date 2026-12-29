"""Write another service's name on the tickets in an MIT credential cache.

    relabel.py FROM_CACHE TO_CACHE SERVICE/INSTANCE

The name on a ticket is outside its seal, so anybody can change it. A server has to notice.
"""
import struct
import sys

data = open(sys.argv[1], "rb").read()
new = [p.encode() for p in sys.argv[3].split("/")]
at = 0


def take(fmt):
    global at
    out = struct.unpack_from(">" + fmt, data, at)
    at += struct.calcsize(">" + fmt)
    return out


def blob():
    global at
    (n,) = take("I")
    at += n
    return data[at - n : at]


def principal():
    kind, count = take("II")
    return kind, [blob() for _ in range(count + 1)]


def pack_principal(kind, parts):
    return struct.pack(">II", kind, len(parts) - 1) + b"".join(struct.pack(">I", len(p)) + p for p in parts)


def tlv(tag, body):
    n = len(body)
    k = (n.bit_length() + 7) // 8
    return bytes([tag]) + (bytes([n]) if n < 128 else bytes([0x80 | k]) + n.to_bytes(k, "big")) + body


def elements(d):
    i, out = 0, []
    while i < len(d):
        n, h = d[i + 1], 2
        if n & 0x80:
            k = n & 0x7F
            n, h = int.from_bytes(d[i + 2 : i + 2 + k], "big"), 2 + k
        out.append((d[i], d[i + h : i + h + n]))
        i += h + n
    return out


def renamed(ticket):
    parts = elements(elements(elements(ticket)[0][1])[0][1])
    name = tlv(0x30, tlv(0xA0, b"\x02\x01\x02") + tlv(0xA1, tlv(0x30, b"".join(tlv(0x1B, p) for p in new))))
    return tlv(0x61, tlv(0x30, b"".join(tlv(t, name if t == 0xA2 else b) for t, b in parts)))


assert take("H") == (0x0504,), "not a version 4 cache"
(header,) = take("H")
at += header
principal()
out = data[:at]
changed = 0
while at < len(data):
    start = at
    principal()
    middle = at
    kind, server = principal()
    rest = at
    take("H")
    blob()
    take("IIII")
    take("BI")
    for _ in range(2):
        for _ in range(take("I")[0]):
            take("H")
            blob()
    before = at
    ticket = blob()
    after = at
    blob()
    if server[0] == b"X-CACHECONF:":
        out += data[start:at]
        continue
    changed += 1
    ticket = renamed(ticket)
    out += data[start:middle] + pack_principal(2, [server[0], *new]) + data[rest:before] + struct.pack(">I", len(ticket)) + ticket + data[after:at]
open(sys.argv[2], "wb").write(out)
sys.exit(0 if changed else "no tickets")
