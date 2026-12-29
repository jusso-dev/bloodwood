"""A TCP forwarder on loopback that can fail on request: forward.py PORT SERVER_PORT FOLDER

While FOLDER holds a file named `cut`, every open connection is closed, once.
While it holds `mute`, what the server says is thrown away, and the connection is then closed: the
server has acted, and the client never hears of it.
"""
import os
import selectors
import socket
import sys
import time

port, server, folder = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
select = selectors.DefaultSelector()
listener = socket.socket()
listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
listener.bind(("127.0.0.1", port))
listener.listen(8)
select.register(listener, selectors.EVENT_READ, None)
pairs = {}  # socket -> (other socket, comes from the server)
mute_since = None


def close(sock):
    other = pairs.pop(sock, (None, False))[0]
    for s in (sock, other):
        if s is None:
            continue
        pairs.pop(s, None)
        try:
            select.unregister(s)
        except (KeyError, ValueError):
            pass
        s.close()


def close_all():
    for s in list(pairs):
        if s in pairs:
            close(s)


def asked(name):
    path = os.path.join(folder, name)
    return path if os.path.exists(path) else None


parent = os.getppid()
while os.getppid() == parent:
    if asked("cut"):
        close_all()
        os.remove(asked("cut"))
    if mute_since and time.time() - mute_since > 0.5:
        close_all()
        mute_since = None
        os.remove(os.path.join(folder, "mute"))
    for key, _ in select.select(0.02):
        if key.data is None:
            client, _ = listener.accept()
            upstream = socket.create_connection(("127.0.0.1", server))
            pairs[client] = (upstream, False)
            pairs[upstream] = (client, True)
            select.register(client, selectors.EVENT_READ, "pair")
            select.register(upstream, selectors.EVENT_READ, "pair")
            continue
        sock = key.fileobj
        if sock not in pairs:
            continue
        other, from_server = pairs[sock]
        try:
            data = sock.recv(65536)
        except OSError:
            data = b""
        if not data:
            close(sock)
        elif from_server and asked("mute"):
            mute_since = mute_since or time.time()
        else:
            try:
                other.sendall(data)
            except OSError:
                close(sock)
