"""Send odd requests to Kerberos over HTTPS.

    proxy_check.py PORT CA_FILE          odd requests, one at a time
    proxy_check.py PORT CA_FILE LDAPS    a crowd that trickles, while LDAP clients want an answer
"""
import socket
import ssl
import struct
import sys
import threading
import time

port, ca = int(sys.argv[1]), sys.argv[2]
context = ssl.create_default_context(cafile=ca)


def tlv(tag, body):
    n = len(body)
    k = (n.bit_length() + 7) // 8
    return bytes([tag]) + (bytes([n]) if n < 128 else bytes([0x80 | k]) + n.to_bytes(k, "big")) + body


def message(kerberos, realm=b"CORP.EXAMPLE.TEST", length=None, more=b""):
    m = struct.pack(">I", len(kerberos) if length is None else length) + kerberos
    return tlv(0x30, tlv(0xA0, tlv(4, m)) + (tlv(0xA1, tlv(0x1B, realm)) if realm else b"") + more)


def post(body, path="/KdcProxy", method="POST", extra=""):
    return f"{method} {path} HTTP/1.1\r\nHost: localhost\r\nContent-Length: {len(body)}\r\n{extra}\r\n".encode() + body


def connect():
    return context.wrap_socket(socket.create_connection(("127.0.0.1", port), timeout=20), server_hostname="localhost")


def ask(data, pieces=1):
    with connect() as s:
        size = max(1, len(data) // pieces)
        for i in range(0, len(data), size):
            s.sendall(data[i : i + size])
        got = b""
        try:
            while part := s.recv(65536):
                got += part
        except ssl.SSLEOFError:
            pass
    return int(got.split(b" ")[1]) if got.startswith(b"HTTP/1.1 ") else got[:40]


def name(kind, *parts):
    return tlv(0x30, tlv(0xA0, tlv(2, bytes([kind]))) + tlv(0xA1, tlv(0x30, b"".join(tlv(0x1B, p) for p in parts))))


realm = b"CORP.EXAMPLE.TEST"
body = tlv(0x30, tlv(0xA0, tlv(3, bytes(5))) + tlv(0xA1, name(1, b"ann")) + tlv(0xA2, tlv(0x1B, realm)) + tlv(0xA3, name(2, b"krbtgt", realm))
           + tlv(0xA5, tlv(0x18, b"20370101000000Z")) + tlv(0xA7, tlv(2, b"\x07")) + tlv(0xA8, tlv(0x30, tlv(2, b"\x12"))))
as_req = tlv(0x6A, tlv(0x30, tlv(0xA1, tlv(2, b"\x05")) + tlv(0xA2, tlv(2, b"\x0a")) + tlv(0xA4, body)))
good = post(message(as_req))


def crowd(ldaps, size=240, seconds=12):
    """Hold as many connections as the server lets us, a byte on each now and then, and open new ones for those
    that it ends. Returns how many LDAP clients got an answer meanwhile."""
    held, stop = [], threading.Event()

    def trickle():
        while not stop.is_set():
            for s in held[:]:
                try:
                    s.send(b"\0")
                    if s.recv(1) == b"":
                        raise OSError
                except BlockingIOError:
                    pass
                except OSError:
                    held.remove(s)
                    s.close()
            while len(held) < size and not stop.is_set():
                try:
                    s = socket.create_connection(("127.0.0.1", port), timeout=2)
                    # The start of a long TLS message whose rest never comes.
                    s.send(b"\x16\x03\x01\x3f\x00\x01")
                    s.setblocking(False)
                    held.append(s)
                except OSError:
                    break
            time.sleep(0.15)

    thread = threading.Thread(target=trickle)
    thread.start()
    time.sleep(3)
    asked = answered = 0
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        asked += 1
        try:
            with context.wrap_socket(socket.create_connection(("127.0.0.1", ldaps), timeout=3), server_hostname="localhost") as s:
                s.sendall(bytes.fromhex("300c020101600702010304008000"))
                answered += s.recv(100)[:1] == b"0"
        except OSError:
            pass
        time.sleep(0.3)
    stop.set()
    thread.join()
    for s in held:
        s.close()
    return asked, answered


if len(sys.argv) > 3:
    asked, answered = crowd(int(sys.argv[3]))
    print(f"{answered} of {asked} LDAP clients got an answer")
    sys.exit(0 if asked > 10 and answered == asked else 1)
cases = [
    ("a proper request", 200, good, 1),
    ("the same in 150 pieces", 200, good, 150),
    ("the domain's short name", 200, post(message(as_req, b"CORP")), 1),
    ("a hint for finding a server", 200, post(message(as_req, more=tlv(0xA2, tlv(2, b"\x40\x00\x00\x00")))), 1),
    ("the path in other letters", 200, post(message(as_req), "/kdcproxy"), 1),
    ("another domain", 404, post(message(as_req, b"OTHER.EXAMPLE.TEST")), 1),
    ("no domain", 400, post(message(as_req, None)), 1),
    ("another path", 404, post(message(as_req), "/"), 1),
    ("a GET", 405, b"GET /KdcProxy HTTP/1.1\r\nHost: localhost\r\n\r\n", 1),
    ("a length inside that is wrong", 400, post(message(as_req, length=5)), 1),
    ("a message that is not Kerberos", 400, post(message(b"hello there")), 1),
    ("half a Kerberos message", 400, post(message(as_req[:40])), 1),
    ("no body", 400, post(b""), 1),
    ("a body that is too long", 413, post(b"")[:-4].replace(b"Content-Length: 0", b"Content-Length: 1000000") + b"\r\n\r\n", 1),
    ("a chunked body", 501, post(b"", extra="Transfer-Encoding: chunked\r\n"), 1),
    ("two lengths", 400, post(b"", extra="Content-Length: 3\r\n"), 1),
    ("endless headers", 431, b"POST /KdcProxy HTTP/1.1\r\n" + b"X: y\r\n" * 3000, 1),
    ("no HTTP at all", 400, b"\x16\x03\x01\r\n\r\n", 1),
]
bad = 0
for what, want, data, pieces in cases:
    got = ask(data, pieces)
    bad += got != want
    print(f"{'ok  ' if got == want else 'BAD '} {what}: {got}" + ("" if got == want else f", not {want}"))
# A client that stops in the middle keeps nobody waiting.
with connect() as slow:
    slow.sendall(good[:60])
    started = time.monotonic()
    if ask(good) != 200 or time.monotonic() - started > 5:
        bad += 1
        print("BAD  others had to wait")
# Neither does one that sends a byte now and then, and it cannot do so for ever.
with connect() as slow:
    started = time.monotonic()
    try:
        for i in range(200):
            slow.sendall(good[i : i + 1])
            time.sleep(0.25)
    except OSError:
        pass
    lasted = time.monotonic() - started
    if not 10 < lasted < 40:
        bad += 1
    print(f"a byte at a time: closed after {lasted:.0f} s")
sys.exit(1 if bad else 0)
