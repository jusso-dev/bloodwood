"""Send a bind with a wrong password, a question, a bind with the right one and the question again, all at
once. The answers have to come in order.  pipeline_check.py LDAPS_PORT NAME WRONG RIGHT"""
import socket, ssl, sys, time

context = ssl.create_default_context()
context.check_hostname, context.verify_mode = False, ssl.CERT_NONE


def tl(k, b):
    assert len(b) < 128
    return bytes([k, len(b)]) + b


def bind(n, password):
    return tl(0x30, tl(2, bytes([n])) + tl(0x60, tl(2, b"\3") + tl(4, sys.argv[2].encode()) + tl(0x80, password.encode())))


def who(n):
    return tl(0x30, tl(2, bytes([n])) + tl(0x77, tl(0x80, b"1.3.6.1.4.1.4203.1.11.3")))


s = context.wrap_socket(socket.create_connection(("127.0.0.1", int(sys.argv[1])), timeout=8))
s.sendall(bind(1, sys.argv[3]) + who(2) + bind(3, sys.argv[4]) + who(4))
got, seen = b"", []
end = time.time() + 8
while len(seen) < 4 and time.time() < end:
    got += s.recv(4096)
    seen, at = [], 0
    while at + 2 <= len(got):
        size = got[at + 1]
        head = 2
        if size & 0x80:
            head += size & 0x7F
            size = int.from_bytes(got[at + 2 : at + head], "big")
        if at + head + size > len(got):
            break
        body = got[at + head : at + head + size]
        # The message id, and the result code of the operation in it.
        op = body[4:] if not body[4] & 0x80 else body[4 + (body[4] & 0x7F) :]
        seen.append((body[2], b"\x0a\x01\x31" in body[:16], b"u:CORP" in body))
        at += head + size
print(seen)
assert [x[0] for x in seen] == [1, 2, 3, 4], "not in order"
assert seen[0][1] and not seen[1][2] and not seen[2][1] and seen[3][2], "wrong answers"
