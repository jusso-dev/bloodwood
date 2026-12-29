"""Check that no ticket in an MIT credential cache lasts longer than some seconds from now.

    ticket_end.py CACHE SECONDS

Reads the cache itself, because klist prints times to the minute and in the local zone.
"""
import struct
import sys
import time

data = open(sys.argv[1], "rb").read()
limit = time.time() + int(sys.argv[2]) + 5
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
    _, count = take("II")
    return [blob() for _ in range(count + 1)]


assert take("H") == (0x0504,), "not a version 4 cache"
(header,) = take("H")
at += header
principal()
tickets = 0
while at < len(data):
    principal()
    server = principal()
    take("H")
    blob()
    _, _, end, renew = take("IIII")
    take("BI")
    for _ in range(2):
        (n,) = take("I")
        for _ in range(n):
            take("H")
            blob()
    blob()
    blob()
    if server[0] == b"X-CACHECONF:":
        continue
    tickets += 1
    if end > limit or renew > limit:
        sys.exit(f"{b'/'.join(server[1:]).decode()} lasts too long: {end - time.time():.0f} s, renewable {renew - time.time():.0f} s")
sys.exit(0 if tickets else "no tickets")
