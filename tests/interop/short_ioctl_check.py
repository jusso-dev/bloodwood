"""Send control requests that end too early, with Impacket. The server has to refuse them and go on."""
import struct, sys
from impacket.smbconnection import SMBConnection

domain, user = sys.argv[1:3]


def connect():
    c = SMBConnection(f"dc1.{domain}", "127.0.0.1")
    c.kerberosLogin(user, "", domain, kdcHost="127.0.0.1", useCache=True)
    return c


conn = connect()
smb = conn.getSMBServer()
tree = conn.connectTree("IPC$")
for size in (8, 9, 15, 20, 23, 40, 55):
    p = smb.SMB_PACKET()
    p["Command"] = 11
    p["TreeID"] = tree
    p["Data"] = (struct.pack("<HHI", 57, 0, 0x140204) + bytes(56))[:size]
    status = smb.recvSMB(smb.sendSMB(p))["Status"]
    assert status != 0, size
print([s["shi1_netname"] for s in connect().listShares()])
