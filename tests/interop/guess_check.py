"""Failed sign-ins, many or two at a time.
  guess_check.py burst LDAPS_PORT NAME THRESHOLD   wrong binds on 40 connections at once
  guess_check.py pair KERBEROS_PORT ACCOUNT        two wrong Kerberos requests in one TCP message
  guess_check.py offer KERBEROS_PORT ACCOUNT       offer SPAKE over UDP and go away
  guess_check.py https HTTPS_PORT ACCOUNT CA HOST  a wrong one over HTTPS, checked against HOST
  guess_check.py many KERBEROS_PORT ACCOUNT        the same one on 20 TCP connections, none of which may hang
  guess_check.py repeat KERBEROS_PORT ACCOUNT      the same one from two UDP ports and over TCP"""
import os, socket, ssl, struct, sys, threading, time


def tl(k, b):
    n = len(b)
    return bytes([k]) + (bytes([n]) if n < 128 else b"\x82" + struct.pack(">H", n)) + b


def number(n):
    return tl(2, n.to_bytes(n.bit_length() // 8 + 1, "big"))


def name(kind, *parts):
    return tl(0x30, tl(0xA0, number(kind)) + tl(0xA1, tl(0x30, b"".join(tl(0x1B, p) for p in parts))))


def request(nonce, account, offer=False):
    realm = b"CORP.EXAMPLE.TEST"
    body = tl(0x30, tl(0xA0, tl(3, b"\0\0\0\0\0")) + tl(0xA1, name(1, account)) + tl(0xA2, tl(0x1B, realm)) + tl(0xA3, name(2, b"krbtgt", realm))
              + tl(0xA5, tl(0x18, b"20370101000000Z")) + tl(0xA7, number(nonce)) + tl(0xA8, tl(0x30, number(18))))
    proof = tl(0x30, tl(0xA0, number(18)) + tl(0xA2, tl(4, os.urandom(56))))
    pa = tl(0x30, tl(0x30, tl(0xA1, number(2)) + tl(0xA2, tl(4, proof))))
    if offer:
        groups = tl(0xA0, tl(0x30, tl(0xA0, tl(0x30, number(1)))))
        pa = tl(0x30, tl(0x30, tl(0xA1, tl(2, b"\0\x97")) + tl(0xA2, tl(4, groups))))
    return tl(0x6A, tl(0x30, tl(0xA1, number(5)) + tl(0xA2, number(10)) + tl(0xA3, pa) + tl(0xA4, body)))


port, who = int(sys.argv[2]), sys.argv[3].encode()
if sys.argv[1] == "https":
    m = request(14, who)
    m = struct.pack(">I", len(m)) + m
    body = tl(0x30, tl(0xA0, tl(4, m)) + tl(0xA1, tl(0x1B, b"CORP.EXAMPLE.TEST")))
    with ssl.create_default_context(cafile=sys.argv[4]).wrap_socket(socket.create_connection(("127.0.0.1", port), timeout=8), server_hostname=sys.argv[5]) as s:
        s.sendall(f"POST /KdcProxy HTTP/1.1\r\nHost: {sys.argv[5]}\r\nContent-Length: {len(body)}\r\n\r\n".encode() + body)
        got = b""
        while part := s.recv(4096):
            got += part
    print(got[:40])
    sys.exit(0 if got.startswith(b"HTTP/1.1 200 ") and b"\xa6\x03\x02\x01\x18" in got else 1)
if sys.argv[1] == "many":
    m = request(15, who)
    all_of_them = [socket.create_connection(("127.0.0.1", port), timeout=8) for _ in range(20)]
    for s in all_of_them:
        s.sendall(struct.pack(">I", len(m)) + m)
    answered = ended = 0
    for s in all_of_them:
        try:
            if s.recv(4096):
                answered += 1
            else:
                ended += 1
        except ConnectionError:
            ended += 1
        except TimeoutError:
            pass
    print(f"{answered} answered, {ended} closed")
    sys.exit(0 if answered == 16 and ended == 4 else 1)
if sys.argv[1] == "offer":
    socket.socket(socket.AF_INET, socket.SOCK_DGRAM).sendto(request(13, who, True), ("127.0.0.1", port))
    sys.exit(0)
if sys.argv[1] == "pair":
    s = socket.create_connection(("127.0.0.1", port), timeout=6)
    a, b = request(11, who), request(12, who)
    t = time.time()
    s.sendall(struct.pack(">I", len(a)) + a + struct.pack(">I", len(b)) + b)
    s.shutdown(socket.SHUT_WR)
    got = b""
    while True:
        part = s.recv(4096)
        if not part:
            break
        got += part
    sizes = []
    while len(got) >= 4:
        n = struct.unpack(">I", got[:4])[0]
        # KRB-ERROR with code 24, a failed proof of the password.
        sizes.append(got[4:5] == b"\x7e" and b"\xa6\x03\x02\x01\x18" in got[4 : 4 + n])
        got = got[4 + n :]
    print(sizes, round(time.time() - t, 2))
    sys.exit(sizes != [True, True])

if sys.argv[1] == "repeat":
    a = request(13, who)
    t = time.time()
    ports = [socket.socket(socket.AF_INET, socket.SOCK_DGRAM) for _ in range(2)]
    for s in ports:
        s.settimeout(8)
        s.sendto(a, ("127.0.0.1", port))
        time.sleep(0.2)
    line = socket.create_connection(("127.0.0.1", port), timeout=8)
    line.sendall(struct.pack(">I", len(a)) + a)
    got = [s.recv(4096) for s in ports] + [line.recv(4096)[4:]]
    took = time.time() - t
    print([x[:1] == b"\x7e" and b"\xa6\x03\x02\x01\x18" in x for x in got], round(took, 1), "s")
    # They waited, so the question was out all the while.
    sys.exit(not (took > 2 and all(x[:1] == b"\x7e" and b"\xa6\x03\x02\x01\x18" in x for x in got)))

context = ssl.create_default_context()
context.check_hostname, context.verify_mode = False, ssl.CERT_NONE
lines = [context.wrap_socket(socket.create_connection(("127.0.0.1", port), timeout=10)) for _ in range(40)]
answers = []


def guess(i, s):
    s.sendall(tl(0x30, tl(2, b"\1") + tl(0x60, tl(2, b"\3") + tl(4, who) + tl(0x80, b"guess-%d" % i))))
    answers.append(s.recv(2000))


threads = [threading.Thread(target=guess, args=x) for x in enumerate(lines)]
for t in threads:
    t.start()
for t in threads:
    t.join()
tried, locked = sum(b"data 52e" in a for a in answers), sum(b"data 775" in a for a in answers)
print(f"{tried} guesses were checked, {locked} met a locked account")
sys.exit(not (tried == int(sys.argv[4]) and tried + locked == 40))
