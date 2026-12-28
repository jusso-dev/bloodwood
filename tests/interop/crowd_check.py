"""Crowd one server from this machine: long queues, clients that do not read, and many strangers.
Somebody else has to get an answer quickly all the while.  crowd_check.py LDAPS_PORT PASSWORD STRANGERS"""
import socket, ssl, struct, sys, threading, time

port, password, strangers = int(sys.argv[1]), sys.argv[2].encode(), int(sys.argv[3])
context = ssl.create_default_context()
context.check_hostname, context.verify_mode = False, ssl.CERT_NONE


def tl(k, b):
    n = len(b)
    return bytes([k]) + (bytes([n]) if n < 128 else b"\x84" + struct.pack(">I", n)) + b


def search(n, base, scope, attr, value):
    return tl(0x30, tl(2, bytes([n])) + tl(0x63, tl(4, base) + tl(10, bytes([scope])) + tl(10, b"\0") + tl(2, b"\0") + tl(2, b"\0") + tl(1, b"\0") + tl(0xA3, tl(4, attr) + tl(4, value)) + tl(0x30, b"")))


ROOT = tl(0x30, tl(2, b"\x09") + tl(0x63, tl(4, b"") + tl(10, b"\0") + tl(10, b"\0") + tl(2, b"\0") + tl(2, b"\0") + tl(1, b"\0") + tl(0x87, b"objectClass") + tl(0x30, b"")))
BASE = b"DC=corp,DC=example,DC=test"


def connect(sign_in=True):
    s = context.wrap_socket(socket.create_connection(("127.0.0.1", port), timeout=20))
    if sign_in:
        s.sendall(tl(0x30, tl(2, b"\1") + tl(0x60, tl(2, b"\3") + tl(4, b"administrator@corp.example.test") + tl(0x80, password))))
        assert s.recv(1000)[-7:-4] == b"\n\1\0", "sign-in failed"
    return s


def worst(seconds):
    """The longest that a new client waits for its first answer."""
    slow, end = 0, time.time() + seconds
    while time.time() < end:
        t = time.time()
        s = connect()
        s.sendall(search(3, BASE, 2, b"sAMAccountName", b"guest"))
        assert s.recv(2000)
        s.close()
        slow = max(slow, time.time() - t)
        time.sleep(0.05)
    return slow


def check(name, ok, detail):
    print(("ok    " if ok else "FAIL  ") + f"{name} ({detail})", flush=True)
    return not ok


def push(s, data):
    try:
        s.sendall(data)
    except OSError:
        pass


fails = 0
quiet = worst(2)
busy = connect()
threading.Thread(target=push, args=(busy, search(2, BASE, 2, b"description", b"nothing like it") * 60000), daemon=True).start()
time.sleep(0.5)
w = worst(6)
fails += check("a queue of 60,000 searches does not keep others waiting", w < 5 + quiet, f"{w:.1f} s at worst, {quiet:.1f} s before")
busy.close()

deaf = [connect(False) for _ in range(20)]
for s in deaf:
    threading.Thread(target=push, args=(s, ROOT * 20000), daemon=True).start()
time.sleep(2)
w = worst(4)
fails += check("clients that do not read their answers do no harm", w < 5 + quiet, f"{w:.1f} s at worst")
for s in deaf:
    s.close()

held = []
for _ in range(strangers):
    try:
        held.append(socket.create_connection(("127.0.0.1", port), timeout=5))
    except OSError:
        break
time.sleep(2.5)
try:
    w = worst(3)
except (OSError, AssertionError) as e:
    w = 99
fails += check(f"{len(held)} silent strangers do not keep others out", w < 5 + quiet, f"{w:.1f} s at worst")
sys.exit(fails)
