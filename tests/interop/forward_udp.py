"""Forward UDP ports in one process: forward_udp.py ADDRESS HOST PORT:SERVER_PORT...

Each client gets its own socket towards the server, so that answers find their way back. Starting a
process for each client, as socat does, loses packets on a busy machine.
"""
import resource
import selectors
import socket
import sys
import time

address, host, pairs = sys.argv[1], sys.argv[2], sys.argv[3:]
# One socket for each recent client adds up, so allow as many as the system does.
hard = resource.getrlimit(resource.RLIMIT_NOFILE)[1]
resource.setrlimit(resource.RLIMIT_NOFILE, (hard, hard))
IDLE = 10
select = selectors.DefaultSelector()
clients = {}


def listen(port, target):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 1 << 20)
    s.bind((address, port))
    select.register(s, selectors.EVENT_READ, (None, target))


for p in pairs:
    port, target = map(int, p.split(":"))
    listen(port, target)
while True:
    for key, _ in select.select(1):
        origin, target = key.data
        try:
            data, sender = key.fileobj.recvfrom(65535)
        except OSError:
            continue
        if origin:
            front, client = origin
            front.sendto(data, client)
            continue
        way = clients.get((key.fileobj, sender))
        if not way:
            way = [socket.socket(socket.AF_INET, socket.SOCK_DGRAM), 0]
            way[0].connect((host, target))
            select.register(way[0], selectors.EVENT_READ, ((key.fileobj, sender), target))
            clients[key.fileobj, sender] = way
        way[1] = time.time()
        way[0].send(data)
    for name, way in list(clients.items()):
        if time.time() - way[1] > IDLE:
            select.unregister(way[0])
            way[0].close()
            del clients[name]
