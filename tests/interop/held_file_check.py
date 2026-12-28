"""Open a SYSVOL file on the PDC emulator, move the role away, then try to change the file.

Usage: held_file_check.py HOLDER OTHER DOMAIN    (needs an administrator's ticket)
"""
import os
import signal
import subprocess
import sys
from impacket.smbconnection import SMBConnection, SessionError

signal.alarm(60)
holder, other, domain = sys.argv[1:4]
subprocess.run(["kvno", "-q", "cifs/" + holder], check=True)
os.environ["KRB5CCNAME"] = "/tmp/krb5cc_0"
path = domain + "\\scripts\\held.txt"
s = SMBConnection(holder, holder)
s.kerberosLogin("Administrator", "", domain, useCache=True)
tree = s.connectTree("sysvol")
file = s.createFile(tree, path)
s.writeFile(tree, file, b"before")

base = ",".join("DC=" + x for x in domain.split("."))
sid = subprocess.run(["ldapsearch", "-N", "-Q", "-LLL", "-Y", "GSSAPI", "-H", "ldap://" + other, "-b", base, "-s", "base", "objectSid"], capture_output=True, text=True, check=True).stdout
sid = [l.split(":: ")[1] for l in sid.splitlines() if l.startswith("objectSid")][0]
move = f"dn:\nchangetype: modify\nadd: becomePdc\nbecomePdc:: {sid}\n"
subprocess.run(["ldapmodify", "-N", "-Q", "-Y", "GSSAPI", "-H", "ldap://" + other], input=move, text=True, check=True)
for what in (lambda: s.writeFile(tree, file, b"after"), lambda: s.deleteFile("sysvol", path)):
    try:
        what()
    except SessionError as e:
        assert "ACCESS_DENIED" in str(e), e
    else:
        sys.exit("the old holder still takes changes")
# What was written before the move came along with the role.
kvno = subprocess.run(["kvno", "-q", "cifs/" + other], check=True)
r = subprocess.run(["smbclient", "//%s/sysvol" % other, "--use-kerberos=required", "-c", f"get {path} /tmp/held"], capture_output=True, text=True)
assert open("/tmp/held", "rb").read() == b"before", r.stdout + r.stderr
print("done")
