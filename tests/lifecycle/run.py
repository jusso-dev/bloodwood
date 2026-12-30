#!/usr/bin/env python3
"""What happens to a domain over its life: upgrades, backups, restores and accidents.

    tests/lifecycle/old.sh                 build the older version first
    tests/lifecycle/run.py [PART...]       PART: one two back snapshot long machine lost killed full
                                           away three holder older policies applications

Needs build/bloodwood, OpenLDAP's tools and MIT Kerberos. LIFECYCLE_OFFSET moves the ports.
"""
import os
import random
import re
import shutil
import subprocess
import sys
import threading
import time
import traceback
from concurrent.futures import ThreadPoolExecutor

from lab import ADMIN_PW, BASE, CONFIG, NEW, OLD, ROOT, Failed, Lab, Server, differences, may_reset, sid_bytes, soon
from webapp import Browser, WebApp

OLD_PROGRAM = OLD / "bloodwood"
# The first version in which applications hear of sign-outs. It forgot sessions when it stopped.
FORGETFUL = OLD.parent / "old-applications" / "bloodwood"
ANN = "New-Gum-Leaf-99"
DESK = "Green-Lamp-Oak-51"
SALES = f"OU=Sales,{BASE}"


def fill(s):
    """A small company, with everything that an upgrade must not lose."""
    s.do("feature", "enable", "recycle-bin")
    for ou in ("Sales", "Service"):
        s.do("ou", "add", ou)
    s.do("ou", "add", "Field team", "--in", SALES)
    s.do("policy", "set", "min-age=0", "history=5", "lockout-threshold=4")
    for name, full, ou, pw in [("ann", "Ann Lee", SALES, "First-Gum-Leaf-11"), ("bob", "Bob Tan", SALES, "Blue-Gum-Leaf-88"), ("desk", "Desk Person", f"OU=Service,{BASE}", DESK),
                               ("zoe", 'Zoë "Zed" Ng, Jr.', f"OU=Field team,{SALES}", "Snow-Gum-Bark-55"), ("gone", "Gone Tomorrow", SALES, "Paper-Cabinet-Key-72"), ("off", "Off Duty", SALES, "Night-Lamp-Fern-19"),
                               ("rob1", "Rob One", f"OU=Field team,{SALES}", "Tall-Fern-Bark-31"), ("rob2", "Rob Two", f"OU=Field team,{SALES}", "Tall-Fern-Bark-32"),
                               ("web", "Web Server", BASE.replace("DC=corp", "CN=Users,DC=corp"), "Front-Door-Lamp-71")]:
        s.do("user", "add", name, "--name", full, "--ou", ou, "--mail", f"{name}@corp.example.test", given=pw)
    s.do("user", "password", "ann", given=ANN)
    s.do("user", "set", "ann", "title=Head of Sales", "telephoneNumber=+61 2 5550 0100", "description=two\nlines")
    s.do("user", "disable", "off")
    # A hundred people at once, the way that a script would.
    ldif = "".join(f"dn: CN=Person {i:03},OU=Field team,{SALES}\nchangetype: add\nobjectClass: user\nsAMAccountName: p{i:03}\ndisplayName: Person {i:03}\ndepartment: Field\n\n" for i in range(100))
    code, said = s.ldap("ldapmodify", given=ldif)
    if code:
        raise Failed(said)
    # Groups in groups in groups.
    for g in ("staff", "sales", "field", "closers"):
        s.do("group", "add", g)
    s.do("group", "add", "readers", "--scope", "local")
    for g, who in [("closers", "ann"), ("field", "closers"), ("sales", "field"), ("staff", "sales"), ("readers", "staff"), ("sales", "gone"), ("sales", "bob"), ("staff", "gone")]:
        s.do("group", "add-member", g, who)
    # A service desk that may reset passwords below Sales, and nothing else.
    sid = re.search(r"objectSid:? *(S-1-5-21-[0-9-]+)", s.do("search", "(sAMAccountName=desk)", "objectSid")).group(1)
    code, text = s.ldap("ldapsearch", "-LLL", "-o", "ldif-wrap=no", "-b", SALES, "-s", "base", "nTSecurityDescriptor")
    sd = re.search(r"nTSecurityDescriptor:: (\S+)", text).group(1)
    code, said = s.ldap("ldapmodify", given=f"dn: {SALES}\ncontrol: 1.2.840.113556.1.4.801 true:: MAMCAQQ=\nchangetype: modify\nreplace: nTSecurityDescriptor\nnTSecurityDescriptor:: {may_reset(sd, sid_bytes(sid))}\n")
    if code:
        raise Failed(said)
    # Policies with a file, links, a fine-grained password policy, DNS, sites, service names.
    desk_rules = re.search(r"\{[0-9A-F-]+\}", s.do("gpo", "add", "Desk rules")).group(0)
    lock = re.search(r"\{[0-9A-F-]+\}", s.do("gpo", "add", "Screen lock")).group(0)
    s.do("gpo", "link", desk_rules, SALES)
    s.do("gpo", "link", lock, SALES, "--enforced")
    s.do("gpo", "block", f"OU=Field team,{SALES}", "on")
    soon(lambda: (s.home / f"sysvol/corp.example.test/Policies/{desk_rules}/Machine").exists())
    (s.home / f"sysvol/corp.example.test/Policies/{desk_rules}/Machine/note.txt").write_bytes(bytes(range(256)) * 40)
    s.do("pso", "add", "Careful", "--precedence", "10", "--min-length", "20")
    s.do("pso", "apply", "Careful", "closers")
    s.do("dns", "add", "corp.example.test", "wiki", "A", "127.0.0.9")
    s.do("dns", "add-zone", "spare.example.test")
    s.do("site", "add", "Harbour")
    s.do("subnet", "add", "10.1.0.0/16", "Harbour")
    s.do("spn", "add", "web", "HTTP/web.corp.example.test")
    s.do("keytab", "HTTP/web.corp.example.test", "--account", "web", "--out", s.lab.dir / "web.keytab", given="Front-Door-Lamp-71")
    # An administrator for the console's test program, which knows one password.
    s.do("user", "add", "keeper", "--name", "Key Holder", given="Gum-Nut-Harbour-2027")
    s.do("group", "add-member", "Domain Admins", "keeper")
    # Somebody who was deleted, and somebody who locked themselves out.
    s.do("user", "delete", "gone")
    for _ in range(5):
        s.kinit("bob", "wrong", cache="none")


def lives(lab, s, what):
    """Whether the company can still work at this server."""
    lab.check(f"{what}: people sign in with their passwords", s.kinit("ann", ANN) and s.kinit("administrator", ADMIN_PW, "admin") and s.kinit("zoe", "Snow-Gum-Bark-55", "zoe"))
    lab.check(f"{what}: old, wrong, locked and disabled ones do not", not s.kinit("ann", "First-Gum-Leaf-11", "x") and not s.kinit("bob", "Blue-Gum-Leaf-88", "x") and not s.kinit("off", "Night-Lamp-Fern-19", "x"))
    lab.check(f"{what}: a service's key file still fits", s.kvno("HTTP/web.corp.example.test", "admin", lab.dir / "web.keytab"))
    code, text = s.ldap("ldapsearch", "-LLL", "-b", BASE, "(&(sAMAccountName=ann)(memberOf:1.2.840.113556.1.4.1941:=CN=readers,CN=Users," + BASE + "))", "title")
    lab.check(f"{what}: groups in groups count", "Head of Sales" in text, text)
    code, text = s.ldap("ldapsearch", "-LLL", "-b", BASE, "(sAMAccountName=ann)", "tokenGroups", "msDS-ResultantPSO")
    lab.check(f"{what}: the fine-grained password policy applies through them", "Careful" in text, text)


def service_desk(lab, s, what, number):
    """The delegation, used as the service desk uses it."""
    who = "desk@corp.example.test"
    lab.check(f"{what}: the service desk resets a password where it may", s.reset(who, DESK, f"CN=Rob {['', 'One', 'Two'][number]},OU=Field team,{SALES}", "Fresh-Start-Oak-61") == 0 and s.kinit(f"rob{number}", "Fresh-Start-Oak-61", "p"))
    lab.check(f"{what}: and nowhere else", s.reset(who, DESK, f"CN=Web Server,CN=Users,{BASE}", "Fresh-Start-Oak-62") == 50 and s.reset(who, DESK, f"CN=Administrator,CN=Users,{BASE}", "Fresh-Start-Oak-62") == 50)


def console(lab, s, what):
    """The console's own test program, off screen, where it has been built and can draw."""
    program = ROOT / "build" / "bloodwood-e2e"
    if not program.exists():
        lab.lines.append(f"note  {lab.name}: the console was not tried, because build/bloodwood-e2e is missing")
        return
    # From the system disk, because macOS asks for rights when a program elsewhere reaches for the window system.
    here = lab.dir / "console"
    here.mkdir()
    shutil.copy2(program, here)
    r = subprocess.run([str(here / program.name), "upgraded", str(s.home / "tls/ca.pem"), str(s.home / "tls/ca.pem"), str(s.port(10636)), str(here)], capture_output=True, text=True, timeout=120, cwd=here)
    if r.returncode == 3:
        lab.lines.append(f"note  {lab.name}: the console cannot draw off screen here")
        return
    for line in (r.stdout + r.stderr).splitlines():
        if line.startswith(("ok", "FAIL")):
            lab.check(f"{what}, in the console: {line[6:].strip()}", line.startswith("ok"), r.stderr[-600:])
    lab.check(f"{what}: the console went through all of it", r.returncode == 0, r.stderr[-600:])


def undelete(lab, s, what):
    """The recycle bin gives back somebody who was deleted before the upgrade."""
    found = re.search(r"([0-9a-f-]{36}).*Gone Tomorrow", s.do("trash", "list"))
    lab.must(f"{what}: the recycle bin has who was deleted before", found, s.do("trash", "list"))
    s.do("trash", "restore", found.group(1))
    groups = s.ldap("ldapsearch", "-LLL", "-o", "ldif-wrap=no", "-b", BASE, "(sAMAccountName=gone)", "memberOf")[1]
    lab.check(f"{what}: with groups and password", "CN=sales" in groups and "CN=staff" in groups and s.kinit("gone", "Paper-Cabinet-Key-72", "gone"), groups)


def files(s):
    top = s.home / "sysvol"
    return {str(p.relative_to(top)): p.read_bytes() for p in top.rglob("*") if p.is_file()}


# The parts.

def one(lab):
    """One server goes from the older version to this one, the way that the guide says."""
    s = Server(lab, "dc1", lab.offset, program=OLD_PROGRAM)
    s.init()
    lab.must("the older version starts", s.start(), s.said())
    fill(s)
    lives(lab, s, "before")
    before, before_files = s.picture(), files(s)
    lab.must("there is something to lose", len(before) > 2000 and any("isdeleted" in o for o in before.values()), len(before))
    # Stop, copy the home folder, start the new version with the same home.
    s.stop()
    shutil.copytree(s.home, lab.dir / "copy", symlinks=True, ignore=shutil.ignore_patterns("ldapi"))
    s.program = NEW
    lab.must("this version starts with the same home", s.start(), s.said())
    after = s.picture()
    # It leaves out numbers for new accounts, because the folder could also be an old backup. Nothing else changes.
    numbers = ("CN=RID Set,", "CN=RID Manager$,")
    lost = [x for x in differences(before, after) if not x.startswith(numbers)]
    lab.check(f"all {len(before)} objects are the same, with every value and access right", not lost, "\n".join(lost[:12]))
    changed = {x.split(": ")[1] for x in differences(before, after)}
    lab.check("only numbers for new accounts are left out", "from a later block" in s.said() and {"ridnextrid", "ridavailablepool"} <= changed <= {"ridnextrid", "ridavailablepool", "usnchanged", "whenchanged"}, differences(before, after))
    lab.check("the policy files are the same", files(s) == before_files)
    lab.check("a ticket from before the upgrade is still good", s.kvno(f"ldap/dc1.corp.example.test", "cc"))
    lives(lab, s, "after")
    service_desk(lab, s, "after", 1)
    console(lab, s, "after")
    undelete(lab, s, "after")
    # New things work in an old domain.
    s.stop()
    s.settle(passkeys="true", openid="true")
    lab.must("it starts with passkeys and web applications on", s.start(), s.said())
    lab.check("the schema learns what they need", soon(lambda: "has a place for passkeys now" in s.said()), s.said())
    lab.check("an application can be added", s.run("app", "add", "wiki", "https://wiki.example.test/cb")[0])
    s.do("user", "add", "late", given="Tardy-Fern-Oak-33")
    # Forward is the only way: what the older version makes of it.
    s.stop()
    s.program = OLD_PROGRAM
    back = s.start()
    lab.lines.append(f"note  {lab.name}: the older version {'starts' if back else 'does not start'} with a home that this one has used")
    s.stop()
    # The way back is the copy.
    shutil.move(s.home, lab.dir / "broken")
    shutil.copytree(lab.dir / "copy", s.home, symlinks=True)
    lab.must("the older version starts with the copy", s.start(), s.said())
    lab.check("and everything is as it was", not (lost := differences(before, s.picture())), "\n".join(lost[:12]))


def two(lab):
    """Two servers go to this version one after the other, and work together in between."""
    a = Server(lab, "dc1", lab.offset, program=OLD_PROGRAM)
    a.init()
    lab.must("the older version starts", a.start(), a.said())
    b = Server(lab, "dc2", lab.offset + 500, program=OLD_PROGRAM)
    lab.must("a second server joins", *b.join(a))
    lab.must("and starts", b.start(), b.said())
    fill(a)
    step = lambda x, y: x.do("user", "set", "zoe", f"description={time.time_ns()}") and soon(lambda: re.search(r"description: *(\d+)", x.do("search", "(sAMAccountName=zoe)", "description")).group(1) in y.do("search", "(sAMAccountName=zoe)", "description"))
    lab.must("they agree", step(a, b) and step(b, a))
    before = a.picture()
    # First the one without the roles, then the other.
    for n, (up, other) in enumerate([(b, a), (a, b)]):
        up.stop()
        other.do("user", "add", f"meanwhile{n}", given="Mean-While-Oak-44")
        up.program = NEW
        lab.must(f"{up.name} starts with this version", up.start(), up.said())
        lab.check(f"{up.name} catches up with what it missed", soon(lambda: up.run("user", "show", f"meanwhile{n}")[0]))
        lab.check(f"changes go both ways after {up.name}", step(a, b) and step(b, a), a.do("repl") + b.do("repl"))
        lives(lab, a, f"{up.name} upgraded, at dc1")
        lives(lab, b, f"{up.name} upgraded, at dc2")
    new = {o["dn"][0] for g, o in a.picture().items() if g not in before}
    lab.check("nothing was lost on the way", not (before.keys() - a.picture().keys()) and all("meanwhile" in x for x in new), new)
    agree(lab, a, b, "both servers hold the same in the end")
    service_desk(lab, b, "at the second server", 2)
    undelete(lab, b, "at the second server")
    lab.check("and the first one hears of it", soon(lambda: a.run("user", "show", "gone")[0]))
    lab.check("policy files made after the upgrade travel", bool(id := re.search(r"\{[0-9A-F-]+\}", a.do("gpo", "add", "Later rules")).group(0)) and soon(lambda: (b.home / f"sysvol/corp.example.test/Policies/{id}/GPT.INI").exists()))


# What belongs to one server's copy.
OWN = {"usncreated", "usnchanged", "whenchanged", "replpropertymetadata", "msds-replattributemetadata", "ridnextrid", "dscorepropagationdata", "lockouttime", "msds-user-account-control-computed", "msds-userpasswordexpirytimecomputed", "structuralobjectclass", "lastlogoff", "ridpreviousallocationpool"}


def agree(lab, a, b, what):
    """Whether two servers hold the same, after a while to exchange news."""
    left = []

    def same():
        left[:] = differences(a.picture(), b.picture(), OWN)
        return not left

    return lab.check(what, soon(same, 20, 1), "\n".join(left[:12]))


def pair(lab):
    """Two servers of this version, a few people, and a copy of the second server's folder."""
    a, b = Server(lab, "dc1", lab.offset), Server(lab, "dc2", lab.offset + 500)
    a.init()
    lab.must("the first server starts", a.start(), a.said())
    lab.must("the second joins", *b.join(a))
    lab.must("and starts", b.start(), b.said())
    people(b, "early", 3)
    lab.must("both know the people", soon(lambda: knows(a, "early", 3)))
    lab.must("the new one has the policy files", soon(lambda: (b.home / "sysvol.whole").exists()))
    lab.check("and put nothing aside for them", not list(b.home.glob("sysvol.before-*")), b.said())
    return a, b


def people(s, name, n):
    for i in range(n):
        s.do("user", "add", f"{name}{i}", given="Tall-Fern-Bark-31")


def knows(s, name, n=1):
    return all(s.run("user", "show", f"{name}{i}")[0] for i in range(n))


def knows_one(s, name):
    return s.run("user", "show", name)[0]


def told(s, who):
    return s.run("search", f"(sAMAccountName={who})", "description")[1]


def copy(home, to):
    shutil.copytree(home, to, symlinks=True, ignore=shutil.ignore_patterns("ldapi"))


def put_back(lab, s, kept):
    """The copy takes the folder's place."""
    s.stop()
    shutil.rmtree(s.home)
    copy(kept, s.home)


def sids(s):
    """Every security identifier in the domain, with who has it."""
    out = {}
    for o in s.picture().values():
        for x in o.get("objectsid", []):
            if "isdeleted" not in o:
                out.setdefault(x, []).append(o["dn"][0])
    return out


def nobody_twice(lab, *servers):
    twice = [v for s in servers for v in sids(s).values() if len(v) > 1]
    lab.check("no two accounts have one security identifier", not twice, twice)


def same_disk(s):
    """Let a copied folder pass for the original, as it does when a whole disk is put back."""
    x = os.stat(s.home / "secrets.key")
    (s.home / "home.id").write_text(f"{x.st_ino} {x.st_ctime_ns}\n")


def restored(lab, a, b, twins=False):
    """The second server ran from an old copy. Nothing may be lost, and nothing used twice."""
    lab.check("it notices, and takes a new identity", soon(lambda: "under a new identity" in b.said()), b.said())
    lab.check("it gets back what happened since the copy", soon(lambda: knows(b, "since", 3)), b.do("user", "list"))
    lab.check("it makes accounts again", soon(lambda: b.run("user", "add", "later0", given="Tall-Fern-Bark-31")[0]), b.said())
    people(b, "after", 3)
    b.do("user", "set", "early0", "description=changed after the restore")
    lab.check("the first server hears of new accounts and changes", soon(lambda: knows(a, "after", 3) and "changed after the restore" in told(a, "early0")), a.do("repl"))
    if twins:
        said = lambda: re.search(r"ONE SECURITY IDENTIFIER: '(CN=[^']+)' \(made \S+\) and '(CN=[^']+)'", b.said())
        lab.must("it names an account that got a number which somebody had", soon(said) and "CN=twin0," in said().group(0), b.said())
        lab.check("and goes on saying so until it is dealt with", "ONE SECURITY IDENTIFIER" in b.do("repl") and "CN=twin0," in b.do("repl"), b.do("repl"))
        b.do("user", "delete", "twin0")
        lab.check("which it then is", "ONE SECURITY IDENTIFIER" not in b.do("repl"), b.do("repl"))
        b.do("user", "add", "twin0", given="Tall-Fern-Bark-31")
        soon(lambda: knows(a, "twin"))
    agree(lab, a, b, "both servers hold the same")
    nobody_twice(lab, a, b)
    a.do("user", "add", "last0", given="Tall-Fern-Bark-31")
    lab.check("and the second one still hears of the first", soon(lambda: knows(b, "last")))


def back(lab):
    """A backup of one of two servers is put back while the other one runs."""
    a, b = pair(lab)
    b.stop()
    copy(b.home, lab.dir / "copy")
    lab.must("the second goes on after the backup", b.start(), b.said())
    lab.check("and has not taken itself for a copy", "new identity" not in b.said(), b.said())
    people(b, "since", 3)
    lab.must("the first server hears of them", soon(lambda: knows(a, "since", 3)))
    put_back(lab, b, lab.dir / "copy")
    lab.must("the second starts from the copy", b.start(), b.said())
    restored(lab, a, b)


def snapshot(lab):
    """The same with a snapshot of the whole disk, where the folder looks like the original. Somebody works
    on the old state before the first server is heard from."""
    a, b = pair(lab)
    b.stop()
    copy(b.home, lab.dir / "copy")
    lab.must("the second goes on", b.start(), b.said())
    people(b, "since", 3)
    lab.must("the first server hears of them", soon(lambda: knows(a, "since", 3)))
    a.stop()
    put_back(lab, b, lab.dir / "copy")
    same_disk(b)
    lab.must("the second starts from the old state", b.start(), b.said())
    b.do("user", "set", "early1", "description=changed while alone")
    b.do("user", "add", "twin0", given="Tall-Fern-Bark-31")
    # More changes than were lost, so that counting alone would not tell.
    for n in range(30):
        b.do("user", "set", "early2", f"description=number {n}")
    lab.must("the first starts again", a.start(), a.said())
    restored(lab, a, b, twins=True)
    lab.check("what was done while it was alone counts as well", soon(lambda: "changed while alone" in told(a, "early1")), told(a, "early1"))


def long(lab):
    """A server was away for so long that the others have forgotten what was deleted meanwhile."""
    a, b = pair(lab)
    b.stop()
    a.do("user", "delete", "early0")
    a.do("set", f"CN=Directory Service,CN=Windows NT,CN=Services,{CONFIG}", "tombstoneLifetime=0")
    time.sleep(2.1)
    code, said = a.ldap("ldapmodify", given="dn:\nchangetype: modify\nadd: doGarbageCollection\ndoGarbageCollection: 1\n")
    lab.must("the deletion is forgotten", code == 0 and "early0" not in str(a.picture()), said)
    lab.must("the second server comes back", b.start(), b.said())
    b.do("user", "set", "early0", "description=I am still here")
    b.do("user", "set", "early1", "description=changed on the old server")
    time.sleep(4)
    lab.check("whoever was deleted does not come back", not knows(a, "early") and "early0" not in str(a.picture()))
    lab.check("the old server is told what to do", "has been away for longer than deletions are remembered" in b.do("repl"), b.do("repl"))
    lab.check("and the first one says so too", "has been away for longer than deletions are remembered" in a.do("repl"), a.do("repl"))
    good, said = b.run("roles", "take", "rid")
    lab.check("it gets no role either", not good and "away for longer" in said and len(re.findall("DC1,", a.do("roles"))) == 5, said + a.do("roles"))
    lab.check("nobody fills the log with it", b.said().count("away for longer") == 1 and a.said().count("away for longer") <= 1, b.said())
    # What the guide says to do.
    b.stop()
    lab.check("a server that still answers is not removed", b.start() and "still answers" in a.run("server", "remove", "dc2")[1])
    b.stop()
    removed(lab, a, "dc2")
    # The new one can have the old one's name.
    c = Server(lab, "dc2", lab.offset + 250, home=lab.dir / "fresh")
    lab.must("and a new one joined", *c.join(a))
    lab.must("which starts", c.start(), c.said())
    lab.check("and knows who is left", soon(lambda: knows(c, "early") is False and c.run("user", "show", "early1")[0]))
    agree(lab, a, c, "both hold the same")


def removed(lab, s, name):
    """A server that is gone for good is taken out, and nobody is sent to it any more."""
    listed = lambda: s.do("server", "list")
    # Somebody's own alias stays, and is mentioned.
    s.do("dns", "add", "corp.example.test", "files", "CNAME", f"{name}.corp.example.test")
    lab.check(f"{name} is listed", f"{name}.corp.example.test" in listed(), listed())
    good, said = s.run("server", "remove", name)
    lab.check(f"{name} is removed", good and f"{name}.corp.example.test" not in listed(), said)
    lab.check("an alias that somebody made is left alone, and mentioned", "still lead to it: files.corp.example.test" in said and "files" in s.do("dns", "list", "corp.example.test"), said)
    s.do("dns", "remove", "corp.example.test", "files", "CNAME", f"{name}.corp.example.test")
    left = [x for z in ("corp.example.test", "_msdcs.corp.example.test") for x in s.do("dns", "list", z).splitlines() if name in x.split("\t")[0].split(".") or f"{name}.corp" in x]
    lab.check(f"DNS sends nobody to {name}", not left, "\n".join(left))
    lab.check("every zone still has a server that answers for it", all(re.search(rf"(?m)^@\tNS\t.*{s.name}\.corp", s.do("dns", "list", z)) and re.search(rf"(?m)^@\tSOA\t.*{s.name}\.corp", s.do("dns", "list", z)) for z in ("corp.example.test", "_msdcs.corp.example.test")), s.do("dns", "list", "corp.example.test"))
    lab.check(f"the account of {name} is gone", not s.run("user", "show", f"{name.upper()}$")[0])
    lab.check("and it cannot be removed twice, nor the last one", not s.run("server", "remove", name)[0] and "cannot remove itself" in s.run("server", "remove", s.name)[1])


def machine(lab):
    """The only server is lost with its disk. Its backup goes onto an empty machine."""
    s = Server(lab, "dc1", lab.offset)
    s.init()
    lab.must("a server starts", s.start(), s.said())
    fill(s)
    s.stop()
    copy(s.home, lab.dir / "copy")
    lab.must("it goes on after the backup", s.start(), s.said())
    before, old_files = s.picture(), files(s)
    people(s, "since", 3)
    used = set(sids(s))
    s.kill()
    shutil.rmtree(s.home)
    # Another machine has the program and the backup, at another place, and nothing else.
    other = lab.dir / "elsewhere"
    other.mkdir()
    shutil.copy2(NEW, other / "bloodwood")
    copy(lab.dir / "copy", other / "lab")
    t = Server(lab, "dc1", lab.offset, home=other / "lab", program=other / "bloodwood")
    # It has another address, and Kerberos has another port there. The guide says to change the settings.
    t.settle(addresses="127.0.0.7", kerberos_port=t.port(10088) + 2)
    lab.must("the backup starts there", t.start(), t.said())
    lab.check("it says that it is a copy", "this folder is a copy" in t.said(), t.said())
    # Its own identity and the stock of numbers are new, and nothing else is.
    mine = ("CN=NTDS Settings,", "CN=RID Set,", "CN=RID Manager$,")
    lost = [x for x in differences(before, t.picture()) if not x.startswith(mine) and "CN=MicrosoftDNS," not in x]
    lab.check("everything is there as it was at the backup", not lost, "\n".join(lost[:12]))
    lab.check("the policy files too", files(t) == old_files)
    records = {z: t.do("dns", "list", z) for z in ("corp.example.test", "_msdcs.corp.example.test")}
    lab.check("DNS has the new address wherever the old one was, and nothing of the old one", str(records).count("127.0.0.7") == 5 and "127.0.0.1" not in str(records), records)
    lab.check("and the new port", str(records).count(f" {t.port(10088) + 2} ") == 5 and f" {t.port(10088)} " not in str(records), records)
    lab.check("and what an administrator added", "wiki\tA\t3600\t127.0.0.9" in records["corp.example.test"], records)
    lives(lab, t, "restored")
    service_desk(lab, t, "restored", 1)
    undelete(lab, t, "restored")
    people(t, "fresh", 3)
    again = {x for x in sids(t) if x not in set(sum((o.get("objectsid", []) for o in before.values()), []))} & used
    lab.check("nobody gets an identifier that a lost account had", not again, again)
    t.stop()
    lab.must("it starts once more", t.start(), t.said())
    lab.check("and is no copy any more", "this folder is a copy" not in t.said(), t.said())


def lost(lab):
    """Both servers are lost, and there is a backup of one. The guide says how to begin again."""
    a, b = pair(lab)
    fill(a)
    lab.must("both have everything", soon(lambda: b.run("user", "show", "zoe")[0]) and agree(lab, a, b, "they agree"))
    lab.must("the lockout too", soon(lambda: re.search(r"locked +yes", b.do("user", "show", "bob"))), b.do("user", "show", "bob"))
    b.stop()
    copy(b.home, lab.dir / "copy")
    a.kill()
    shutil.move(a.home, lab.dir / "ruined")
    shutil.rmtree(b.home)
    copy(lab.dir / "copy", b.home)
    # The machine has another address.
    b.settle(addresses="127.0.0.8")
    lab.must("the backup starts alone", b.start(), b.said())
    lab.check("people can sign in at once", b.kinit("ann", ANN))
    lab.check("it does not act in roles that it does not have", not b.run("user", "add", "nobody0", given="Tall-Fern-Bark-31")[0])
    lab.check("whoever left since the backup is disabled before anything else", b.run("user", "disable", "zoe")[0] and re.search(r"enabled +no", b.do("user", "show", "zoe")), b.said())
    b.do("user", "enable", "zoe")
    good, said = b.run("roles", "take", "all", "--seize")
    lab.must("it takes the roles by force", good, said)
    removed(lab, b, "dc1")
    lab.check("DNS has the new address, and only that", soon(lambda: "127.0.0.8" in b.do("dns", "list", "corp.example.test") and "127.0.0.1" not in b.do("dns", "list", "corp.example.test")), b.do("dns", "list", "corp.example.test"))
    lab.check("accounts can be made", soon(lambda: b.run("user", "add", "first0", given="Tall-Fern-Bark-31")[0]), b.said())
    lives(lab, b, "alone")
    c = Server(lab, "dc3", lab.offset + 250)
    lab.must("a new server joins", *c.join(b))
    lab.must("and starts", c.start(), c.said())
    agree(lab, b, c, "both hold the same")
    people(c, "second", 2)
    lab.check("the new one makes accounts too", soon(lambda: knows(b, "second", 2)))
    nobody_twice(lab, b, c)
    # Somebody has got the first one's disk to run again, and switches it on.
    shutil.move(lab.dir / "ruined", a.home)
    lab.must("the server that was removed is started by mistake", a.start(), a.said())
    lab.check("it says what is the matter", soon(lambda: "it has no account of this server" in a.do("repl")) and "switch it off" in a.do("server", "list"), a.do("repl"))
    a.run("user", "add", "ghost0", given="Tall-Fern-Bark-31")
    lab.check("and gives the others nothing", b.run("user", "add", "third0", given="Tall-Fern-Bark-31")[0] and soon(lambda: knows(c, "third")) and not any(x.run("user", "show", "ghost0")[0] for x in (b, c)) and "dc1" not in b.do("server", "list"), b.said())
    lab.check("nor gets anything", not knows(a, "third"), a.said())


def stranger(lab):
    """The first server is put back from a backup from before the second one joined, and does not know it. The guide says which to keep."""
    a, b = Server(lab, "dc1", lab.offset), Server(lab, "dc2", lab.offset + 500)
    a.init()
    copy(a.home, lab.dir / "early")
    lab.must("the first server starts", a.start(), a.said())
    lab.must("the second joins", *b.join(a))
    lab.must("and starts", b.start(), b.said())
    people(b, "late", 2)
    lab.must("both know the people", soon(lambda: knows(a, "late", 2)))
    a.stop()
    copy(a.home, lab.dir / "known")
    put_back(lab, a, lab.dir / "early")
    lab.must("the first is back as it was before all that", a.start() and not knows(a, "late"), a.said())
    lab.check("the second says that nobody may have removed it", soon(lambda: "leave it on" in b.do("repl")) and "it has no account of this server" in b.do("server", "list"), b.do("repl"))
    lab.check("and is not taken out from the first by mistake", not a.run("server", "remove", "dc2")[0])
    a.stop()
    lab.must("the one that knows more takes the roles", *b.run("roles", "take", "all", "--seize"))
    removed(lab, b, "dc1")
    c = Server(lab, "dc1", lab.offset + 250, home=lab.dir / "new-dc1")
    lab.servers["old"] = a
    lab.must("a new server joins under the old name", *c.join(b))
    lab.must("and starts", c.start(), c.said())
    agree(lab, b, c, "both hold the same")
    lab.check("nobody is lost", knows(b, "late", 2) and knows(c, "late", 2))
    # The disk of the old one of that name is started by mistake.
    put_back(lab, a, lab.dir / "known")
    lab.must("the old one of that name starts", a.start(), a.said())
    lab.check("and says that a new one has its name", soon(lambda: "another password for the account of this server" in a.do("repl")) and "switch this one off" in a.do("repl"), a.do("repl"))
    lab.check("the new one goes on undisturbed", agree(lab, b, c, "both still hold the same") and "in step" in c.do("repl"), c.do("repl"))
    nobody_twice(lab, b, c)


def killed(lab):
    """The server is killed in the middle of work, again and again."""
    s = Server(lab, "dc1", lab.offset)
    s.init()
    lab.must("a server starts", s.start(), s.said())
    s.do("group", "add", "crew")
    dice, done, lives_left = random.Random(7), [], 12
    for life in range(lives_left):
        stop = threading.Event()

        def work():
            n = 0
            while not stop.is_set():
                name = f"k{life}x{n}"
                n += 1
                # What the server has confirmed must be there afterwards.
                try:
                    if s.run("user", "add", name, given="Tall-Fern-Bark-31")[0]:
                        # Noted at once: the next command may never come back.
                        done.append([name, False])
                        done[-1][1] = s.run("group", "add-member", "crew", name)[0]
                except subprocess.TimeoutExpired:
                    pass

        t = threading.Thread(target=work)
        t.start()
        time.sleep(0.2 + dice.random() * 0.8)
        s.kill()
        stop.set()
        t.join()
        if not lab.check(f"it starts after being killed ({life + 1} of {lives_left})", s.start(), s.said()):
            return
    have = s.picture()
    names = {o["samaccountname"][0]: o for o in have.values() if "samaccountname" in o}
    crew = str(names["crew"].get("member"))
    gone = [n for n, member in done if n not in names or (member and f"CN={n}," not in crew)]
    lab.check(f"all {len(done)} confirmed changes are there", len(done) > 50 and not gone, gone)
    half = [n for n, o in names.items() if n.startswith("k") and n[1].isdigit() and not {"objectsid", "useraccountcontrol", "pwdlastset"} <= o.keys()]
    lab.check("and no account is there by half", not half, half)
    nobody_twice(lab, s)
    lab.check("the last one signs in", s.kinit(done[-1][0], "Tall-Fern-Bark-31"))
    lab.check("it never took itself for a copy", "new identity" not in s.said(since_start=False))
    # An init that is killed leaves something behind, and says how to go on.
    late = Server(lab, "late", lab.offset + 500)
    p = subprocess.Popen([str(NEW), "init", "--domain", "corp.example.test", "--home", str(late.home), "--port-offset", str(late.offset)], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, cwd=ROOT)
    p.stdin.write(ADMIN_PW.encode() + b"\n")
    p.stdin.close()
    soon(lambda: (late.home / "setup.lock").exists(), 10, 0.005)
    p.kill()
    p.wait()
    good, said = late.run("init", "--domain", "corp.example.test", "--port-offset", late.offset, given=ADMIN_PW)
    lab.check("an init that was cut off is noticed", not good and "setup.lock" in said, said)
    shutil.rmtree(late.home)
    late.init()
    lab.check("and works after its folder is removed", late.start(), late.said())


def small_disk(lab, megabytes):
    """A disk of its own that is soon full, or nothing where that takes rights that we do not have."""
    at = lab.dir / "disk"
    at.mkdir()
    if sys.platform == "darwin":
        image = lab.dir / "small.dmg"
        subprocess.run(["hdiutil", "create", "-size", f"{megabytes}m", "-fs", "HFS+", "-volname", "bwlife", str(image)], check=True, capture_output=True, timeout=60)
        subprocess.run(["hdiutil", "attach", str(image), "-nobrowse", "-mountpoint", str(at)], check=True, capture_output=True, timeout=60)
        off = ["hdiutil", "detach", str(at), "-force"]
    else:
        root = [] if os.getuid() == 0 else ["sudo", "-n"]
        if root and not shutil.which("sudo"):
            return None
        if subprocess.run([*root, "mount", "-t", "tmpfs", "-o", f"size={megabytes}m,uid={os.getuid()}", "tmpfs", str(at)], capture_output=True, timeout=30).returncode:
            return None
        off = [*root, "umount", str(at)]
    lab.mounts = [lambda: subprocess.run(off, capture_output=True, timeout=60)]
    return at


def full(lab):
    """The disk is full, and then it is not."""
    disk = small_disk(lab, 60)
    if not disk:
        lab.lines.append("note  full: skipped, because a small disk cannot be mounted here")
        return
    s = Server(lab, "dc1", lab.offset, home=disk / "lab")
    s.init()
    lab.must("a server starts on a small disk", s.start(), s.said())
    people(s, "early", 3)
    before = s.picture()
    filler = open(disk / "filler", "wb")
    try:
        while True:
            filler.write(b"x" * 65536)
            filler.flush()
    except OSError:
        pass
    refused, made = [], []
    for i in range(200):
        good, said = s.run("user", "add", f"extra{i}", given="Tall-Fern-Bark-31")
        if not good:
            refused.append(said)
            if len(refused) > 5:
                break
        else:
            made.append(f"extra{i}")
    lab.check("a change that cannot be saved is refused, and says why", refused and "could not be saved" in refused[0], refused[:1])
    seen = [f"extra{n}" for n in range(i + 1) if s.run("user", "show", f"extra{n}")[0]]
    lab.check("what was refused is not there, and what was confirmed is", seen == made, (seen, made))
    lab.check("the server goes on", s.process.poll() is None and s.kinit("early0", "Tall-Fern-Bark-31"), s.said()[-600:])
    lab.check("it says so in its output", "NOTHING CAN BE SAVED" in s.said(), s.said()[-600:])
    lab.check("wrong passwords still count", [s.kinit("early1", "wrong", "x") for _ in range(12)] and not s.kinit("early1", "Tall-Fern-Bark-31", "x"))
    try:
        filler.close()
    except OSError:
        pass
    (disk / "filler").unlink()
    lab.check("with room again it saves again", soon(lambda: s.run("user", "add", "after0", given="Tall-Fern-Bark-31")[0], 15), s.said()[-600:])
    s.stop()
    lab.must("and starts again", s.start(), s.said())
    after = s.picture()
    names = {o["samaccountname"][0] for o in after.values() if "samaccountname" in o}
    lab.check("with what was confirmed and nothing else", {*made, "after0", "early2"} <= names and {n for n in names if n.startswith("extra")} == set(made), names)
    lab.check("and everything from before", not (before.keys() - after.keys()))


def away(lab):
    """One of two servers is gone for a while. Both sides change things, also the same ones."""
    a, b = pair(lab)
    fill(a)
    lab.must("both have everything", agree(lab, a, b, "they agree"))
    b.stop()
    a.do("user", "delete", "bob")
    a.do("group", "remove-member", "field", "closers")
    a.do("user", "password", "ann", given="Other-Gum-Leaf-and-Bark-12")
    a.do("user", "set", "zoe", "title=Chief", "department=Harbour")
    a.do("set", SALES, "description=changed at the first")
    code, said = a.ldap("ldapmodify", given=f"dn: CN=Person 001,OU=Field team,{SALES}\nchangetype: modrdn\nnewrdn: CN=Person Renamed\ndeleteoldrdn: 1\nnewsuperior: {SALES}\n")
    lab.check("somebody moves and is renamed", code == 0, said)
    rules = re.search(r"\{[0-9A-F-]+\}", a.do("gpo", "add", "Made meanwhile")).group(0)
    a.do("user", "add", "same0", "--name", "Same Name", given="Tall-Fern-Bark-31")
    a.stop()
    lab.must("the other one starts alone", b.start(), b.said())
    # Two changes in one second are a tie, which either can win.
    time.sleep(1.1)
    b.do("user", "set", "zoe", "title=Captain")
    b.do("group", "add-member", "sales", "zoe")
    b.do("user", "set", "bob", "description=changed after he was deleted elsewhere")
    lab.check("people sign in with what it knows", b.kinit("ann", ANN))
    code, said = b.ldap("ldapmodify", given=f"dn: CN=Same Name,CN=Users,{BASE}\nchangetype: add\nobjectClass: contact\n")
    lab.check("a name is used twice", code == 0, said)
    lab.must("the first comes back", a.start(), a.said())
    agree(lab, a, b, "both hold the same after a while")
    for s in (a, b):
        lab.check(f"at {s.name}: the deletion counts, and the new password", not s.run("user", "show", "bob")[0] and s.kinit("ann", "Other-Gum-Leaf-and-Bark-12") and not s.kinit("ann", ANN, "x"))
        text = s.do("search", "(cn=Same Name*)", "objectClass")
        lab.check(f"at {s.name}: both with one name are there", text.count("dn: ") == 2 and "CNF:" in text, text)
        lab.check(f"at {s.name}: the policy's files too", soon(lambda: (s.home / f"sysvol/corp.example.test/Policies/{rules}/GPT.INI").exists()))
    lab.check("the later title won, at both", "Captain" in a.do("search", "(sAMAccountName=zoe)", "title") and "Harbour" in b.do("search", "(sAMAccountName=zoe)", "department"), a.do("search", "(sAMAccountName=zoe)", "title", "department", "replPropertyMetaData") + b.do("search", "(sAMAccountName=zoe)", "title", "department"))
    nobody_twice(lab, a, b)


def three(lab):
    """A disk is put back, and the server on it works, is started again and talks to a third one before the
    second, which knows what was lost, is there."""
    a, b = pair(lab)
    c = Server(lab, "dc3", lab.offset + 250)
    lab.must("a third joins", *c.join(a))
    lab.must("and starts", c.start(), c.said())
    lab.must("it knows the people", soon(lambda: knows(c, "early", 3)))
    # An old state from before the third joined would rightly refuse it.
    lab.must("the second knows the third", soon(lambda: "dc3.corp" in b.do("server", "list") and b.run("user", "show", "DC3$")[0]), b.do("server", "list"))
    # From here on only the first and the second are up.
    c.stop()
    b.stop()
    copy(b.home, lab.dir / "copy")
    lab.must("the second goes on", b.start(), b.said())
    people(b, "since", 3)
    lab.must("the first hears of them", soon(lambda: knows(a, "since", 3)))
    a.stop()
    put_back(lab, b, lab.dir / "copy")
    same_disk(b)
    lab.must("the old state starts", b.start(), b.said())
    lab.must("the third comes back", c.start(), c.said())
    for n in range(20):
        b.do("user", "set", "early2", f"description=number {n}")
    lab.must("the third hears of the work on the old state", soon(lambda: "number 19" in told(c, "early2")), c.do("repl"))
    b.stop()
    lab.must("the old state starts again", b.start(), b.said())
    lab.must("the first comes back", a.start(), a.said())
    restored(lab, a, b)
    lab.check("the third has what was lost as well", soon(lambda: knows(c, "since", 3)), c.do("repl"))
    agree(lab, a, c, "all three hold the same")
    agree(lab, b, c, "whichever two are compared")
    nobody_twice(lab, a, b, c)
    time.sleep(3)
    quiet = [x.said().count("replicated") for x in (a, b, c)]
    time.sleep(4)
    lab.check("and nothing goes round in circles", quiet == [x.said().count("replicated") for x in (a, b, c)], a.said()[-900:])


def holder(lab):
    """The server with all the roles is put back, first from a backup and then as a whole disk."""
    a, b = pair(lab)
    rules = lambda s, name: re.search(r"\{[0-9A-F-]+\}", s.do("gpo", "add", name)).group(0)
    ini = lambda s, id: s.home / f"sysvol/corp.example.test/Policies/{id}/GPT.INI"
    first = rules(a, "Old rules")
    lab.must("both have a policy", soon(lambda: ini(b, first).exists()))
    for round, disk in enumerate((False, True)):
        what = "a disk" if disk else "a backup"
        a.stop()
        copy(a.home, lab.dir / f"copy{round}")
        lab.must(f"{what}: it goes on", a.start(), a.said())
        lab.must(f"{what}: and hears from the other", soon(lambda: a.run("user", "add", f"since{round}", given="Tall-Fern-Bark-31")[0]), a.said())
        later = rules(a, f"Later rules {round}")
        script = a.home / "sysvol/corp.example.test/scripts/start.cmd"
        script.write_text(f"rem newer {round}\n")
        theirs = b.home / "sysvol/corp.example.test/scripts/start.cmd"
        lab.must(f"{what}: the other has what came later", soon(lambda: ini(b, later).exists() and theirs.exists() and f"newer {round}" in theirs.read_text() and knows(b, f"since{round}"[:-1], round + 1)), b.do("repl"))
        if disk:
            b.stop()
        put_back(lab, a, lab.dir / f"copy{round}")
        if disk:
            same_disk(a)
        lab.must(f"{what}: the old state starts", a.start(), a.said())
        if disk:
            # Somebody edits a policy file on the old state before the other server is there.
            script.write_text("rem edited on the old state\n")
            b.start()
        lab.check(f"{what}: it notices", soon(lambda: "under a new identity" in a.said()), a.said())
        lab.check(f"{what}: it fetches the newer policy files, and does not wipe them out elsewhere", soon(lambda: ini(a, later).exists() and script.exists() and f"newer {round}" in script.read_text()) and ini(b, later).exists() and f"newer {round}" in theirs.read_text(), a.said() + a.do("repl"))
        if disk:
            kept = list(a.home.glob("sysvol.before-*/corp.example.test/scripts/start.cmd"))
            lab.check("what was edited on the old state is kept aside", len(kept) == 1 and "old state" in kept[0].read_text() and "are kept in" in a.said(), a.said())
        lab.check(f"{what}: then it is the master of the files again", soon(lambda: "comparing" not in a.do("repl")) and bool(newest := rules(a, f"Newest rules {round}")) and soon(lambda: ini(b, newest).exists()), a.do("repl") + b.do("repl"))
        lab.check(f"{what}: it hands out numbers again", soon(lambda: a.run("user", "add", f"fresh{round}", given="Tall-Fern-Bark-31")[0]), a.said())
        agree(lab, a, b, f"{what}: both hold the same")
        nobody_twice(lab, a, b)


def older(lab):
    """A backup that the older version made is put back with this version, which has nothing to tell by that it
    is one. Then a server is removed and replaced, with the mistakes that people make."""
    s = Server(lab, "dc1", lab.offset, program=OLD_PROGRAM)
    s.init()
    lab.must("the older version starts", s.start(), s.said())
    people(s, "early", 2)
    s.stop()
    copy(s.home, lab.dir / "copy")
    lab.must("it goes on", s.start(), s.said())
    people(s, "since", 3)
    used = set(sids(s))
    before = set(sids(s)) - {x for x, who in sids(s).items() if "CN=since" in who[0]}
    put_back(lab, s, lab.dir / "copy")
    s.program = NEW
    lab.must("this version starts with the backup", s.start(), s.said())
    people(s, "fresh", 3)
    lab.check("nobody gets an identifier that a lost account had", not (set(sids(s)) - before) & used, sids(s))
    # A folder is deleted with everything in it, after somebody in it had been deleted already.
    s.do("feature", "enable", "recycle-bin")
    s.do("ou", "add", "Crew")
    s.do("ou", "add", "Night, shift", "--in", f"OU=Crew,{BASE}")
    for who, ou in [("left", f"OU=Crew,{BASE}"), ("mia", f"OU=Crew,{BASE}"), ("noa", f"OU=Night\\, shift,OU=Crew,{BASE}")]:
        s.do("user", "add", who, "--ou", ou, given="Tall-Fern-Bark-31")
    # What points to somebody is changed when they go, also in the bin.
    s.do("user", "set", "left", f"manager=CN=mia,OU=Crew,{BASE}")
    s.do("user", "delete", "left")
    time.sleep(1.1)
    code, said = s.ldap("ldapdelete", "-e", "!1.2.840.113556.1.4.805", f"OU=Crew,{BASE}")
    lab.must("a folder is deleted with what is in it", code == 0 and not knows_one(s, "mia"), said)
    listed = {x.split("\t")[1]: x.split("\t") for x in s.do("trash", "list").splitlines()}
    lab.check("the bin says where each was", listed["noa"][2] == f"OU=Night\\, shift,OU=Crew,{BASE}" and "DEL:" not in str(listed), listed)
    good, said = s.run("trash", "restore", listed["noa"][0])
    lab.check("somebody whose folder is gone does not come back alone, and it says what to do", not good and listed["Night, shift"][0] in said, said)
    said = s.do("trash", "restore", listed["Crew"][0], "--with-contents")
    lab.check("the folder comes back with what went with it, and nobody else", knows_one(s, "mia") and knows_one(s, "noa") and not knows_one(s, "left") and s.kinit("noa", "Tall-Fern-Bark-31"), said)
    # A second server, which is replaced by a third at the same address before it is removed.
    b = Server(lab, "dc2", lab.offset + 500)
    lab.must("a second joins", *b.join(s))
    b.settle(addresses="127.0.0.5")
    lab.must("and starts", b.start(), b.said())
    lab.must("they meet", soon(lambda: "in step" in s.do("repl") and "127.0.0.5" in s.do("dns", "list", "corp.example.test")), s.do("repl"))
    lab.check("a server with roles is not removed", not (x := b.run("server", "remove", "dc1"))[0] and "still holds the roles" in x[1], x[1])
    b.kill()
    c = Server(lab, "dc3", lab.offset + 250)
    lab.must("another one takes its place", *c.join(s))
    c.settle(addresses="127.0.0.5")
    lab.must("at the same address", c.start(), c.said())
    shared = lambda: re.findall(r"(?m)^(?:@|gc\._msdcs|domaindnszones|forestdnszones)\tA\t\S+\t127\.0\.0\.5", s.do("dns", "list", "corp.example.test"), re.I)
    lab.must("DNS has it", soon(lambda: "dc3\tA" in s.do("dns", "list", "corp.example.test") and len(shared()) == 3), s.do("dns", "list", "corp.example.test"))
    # The first step was made, and then something went wrong.
    code, said = s.ldap("ldapdelete", "-r", f"CN=DC2,CN=Servers,CN=Default-First-Site-Name,CN=Sites,{CONFIG}")
    lab.must("a removal is cut off", code == 0 and "dc2" not in s.do("server", "list"), said)
    lab.check("the account is still there", "servicePrincipalName" in s.do("search", "(sAMAccountName=DC2$)", "servicePrincipalName") or "DC2" in s.do("search", "(sAMAccountName=DC2$)", "cn"))
    # Somebody has started it again meanwhile.
    b.start()
    good, said = s.run("server", "remove", "dc2")
    lab.check("it is not finished while the server runs", not good and "still answers" in said, said)
    b.kill()
    good, said = s.run("server", "remove", "dc2.corp.example.test")
    lab.check("the same command finishes it", good and "Going on from there" in said and "DC2" not in s.do("search", "(sAMAccountName=DC2$)", "cn"), said)
    text = s.do("dns", "list", "corp.example.test") + s.do("dns", "list", "_msdcs.corp.example.test")
    # As a whole word: the names of random identifiers are in there too.
    lab.check("nothing in DNS leads to it", not re.search(r"\bdc2\b", text, re.I), text)
    lab.check("and the one at its address is still found", len(shared()) == 3 and "dc3\tA" in text, text)
    s.do("computer", "add", "desk7")
    lab.check("a member computer is not a server", not (x := s.run("server", "remove", "desk7"))[0] and "no server called" in x[1] and "DESK7" in s.do("search", "(sAMAccountName=DESK7$)", "sAMAccountName").upper(), x[1])
    if os.getuid():
        s.stop()
        (s.home / "home.id").chmod(0)
        lab.check("a server that cannot tell whether its folder is a copy does not start, and says why", not s.start() and "home.id" in s.said(), s.said())
        (s.home / "home.id").chmod(0o600)
        lab.check("and does so when it can", s.start(), s.said())


def policies(lab):
    """The holder of the policy files is put back. A server with older files is there, and the one with the newest
    is not. Then the whole domain is copied to another disk."""
    a, b = pair(lab)
    c = Server(lab, "dc3", lab.offset + 250)
    lab.must("a third joins", *c.join(a))
    lab.must("and starts", c.start(), c.said())
    file = lambda s: s.home / "sysvol/corp.example.test/scripts/start.cmd"
    text = lambda s: file(s).read_text() if file(s).exists() else ""
    file(a).write_text("first")
    lab.must("all have the first state", soon(lambda: text(b) == text(c) == "first"))
    c.stop()
    file(a).write_text("second")
    lab.must("two have the second", soon(lambda: text(b) == "second"))
    a.stop()
    copy(a.home, lab.dir / "copy")
    lab.must("the holder goes on after the backup", a.start(), a.said())
    file(a).write_text("third")
    (file(a).parent / "new.cmd").write_text("new")
    lab.must("and one other has the third", soon(lambda: text(b) == "third" and (file(b).parent / "new.cmd").exists()))
    b.stop()
    put_back(lab, a, lab.dir / "copy")
    a.settle(addresses="127.0.0.6")
    # Started once with nobody there, and then again.
    lab.must("the backup starts alone", a.start(), a.said())
    lab.check("it leaves DNS alone, because it cannot know who is in it", "127.0.0.6" not in a.do("dns", "list", "corp.example.test") and "comparing" in a.do("repl"))
    a.stop()
    lab.must("and again", a.start(), a.said())
    lab.check("also the second time", "127.0.0.6" not in a.do("dns", "list", "corp.example.test"))
    lab.must("the one with older files comes back", c.start(), c.said())
    lab.check("its files are not taken", soon(lambda: "comparing" not in a.do("repl") and text(c) == "second") and text(a) == "second", a.said() + a.do("repl"))
    lab.check("now DNS has the new address", soon(lambda: "127.0.0.6" in a.do("dns", "list", "corp.example.test")), a.said())
    lab.must("the one with the newest comes back", b.start(), b.said())
    lab.check("it keeps them, and the others get them", soon(lambda: text(a) == text(c) == "third" and (file(c).parent / "new.cmd").exists()) and text(b) == "third", a.said() + a.do("repl"))
    file(a).write_text("fourth")
    lab.check("then the holder decides again", soon(lambda: text(b) == text(c) == "fourth"), a.do("repl") + b.do("repl"))
    # Every server is stopped, copied and started from the copy.
    for s in (a, b, c):
        s.stop()
    for s in (a, b, c):
        copy(s.home, lab.dir / f"all-{s.name}")
        put_back(lab, s, lab.dir / f"all-{s.name}")
    file(a).write_text("fifth")
    for s in (a, b, c):
        lab.must(f"{s.name} starts from its copy", s.start(), s.said())
    lab.check("they do not wait for each other for ever", soon(lambda: not any("comparing" in s.do("repl") for s in (a, b, c))) and soon(lambda: text(b) == text(c) == "fifth") and text(a) == "fifth", a.do("repl") + b.do("repl") + c.do("repl"))
    lab.check("and make accounts", all(soon(lambda: s.run("user", "add", f"from{s.name}", given="Tall-Fern-Bark-31")[0]) for s in (a, b, c)))
    lab.check("roles can move", soon(lambda: b.run("roles", "take", "pdc")[0]), b.run("roles", "take", "pdc")[1])
    agree(lab, a, b, "all hold the same")
    agree(lab, b, c, "whichever two are compared")
    nobody_twice(lab, a, b, c)
    time.sleep(2)
    lines = [len(x.said().splitlines()) for x in (a, b, c)]
    time.sleep(4)
    lab.check("and nobody fills the log", [len(x.said().splitlines()) for x in (a, b, c)] == lines, a.said()[-900:] + b.said()[-900:])


def applications(lab):
    """Web applications hear that a session is over, whatever happens to the server in between."""
    a = Server(lab, "dc1", lab.offset, program=FORGETFUL)
    a.init()
    a.settle(passkeys="true", openid="true")
    lab.must("the version of 30 December 2026 starts", a.start(), a.said())
    for who in ("ann", "bea", "cleo", "dora", "eve"):
        a.do("user", "add", who, given=ANN)
    wiki = WebApp(lab, lab.offset + 9443)
    wiki.add_to(a)
    wiki.open()
    try:
        sessions(lab, a, wiki)
    finally:
        wiki.close()


def sessions(lab, a, wiki):
    def comes(who, s=a):
        b = Browser(s)
        lab.must(f"{who} signs in", b.sign_in(who, ANN), s.said())
        sid = b.visit(wiki)
        lab.must(f"and goes to the application", bool(sid), s.said())
        return b, sid

    hears = lambda sid, seconds=30: soon(lambda: sid in wiki.heard, seconds)
    before = comes("ann")[1]
    # The upgrade. What the older version knew was in its memory only.
    a.stop()
    a.program = NEW
    lab.must("this version starts with the same home", a.start(), a.said())
    a.do("user", "disable", "ann")
    lab.check("a session from before the upgrade is not known, as the guide says", "sessions that this server knows" not in a.do("app", "list") and not hears(before, 3), a.do("app", "list"))
    a.do("user", "enable", "ann")
    # Stopped in good order, and an account is switched off right after the start.
    ann, one_sid = comes("ann")
    _, elsewhere = comes("ann")
    _, bea = comes("bea")
    a.stop()
    lab.must("it starts again", a.start(), a.said())
    lab.check("it says what it still knows", "web applications have 3 sessions from before the start" in a.said(), a.said())
    lab.check("the list shows it", "sessions that this server knows  3" in a.do("app", "list"), a.do("app", "list"))
    lab.check("somebody signs out in the browser that was open all the time", ann.sign_out() and hears(one_sid), a.said())
    lab.check("which says nothing about the other browser", elsewhere not in wiki.heard and bea not in wiki.heard)
    a.do("user", "disable", "ann")
    lab.check("an account that is switched off after the restart is out of the application", hears(elsewhere), a.said())
    # Killed the moment after somebody has signed in.
    _, cleo = comes("cleo")
    a.kill()
    lab.must("it starts after it was killed", a.start(), a.said())
    a.do("user", "delete", "cleo")
    lab.check("the session from the last moment before that is known", hears(cleo), a.said())
    # The application is away when it matters, and the server stops before it is back.
    wiki.close()
    a.do("user", "disable", "bea")
    lab.check("an application that is away is waited for", soon(lambda: "HAS NOT HEARD of 1 sign-out(s) yet: localhost port" in a.do("app", "list")), a.do("app", "list") + a.said())
    a.stop()
    lab.must("it starts again", a.start(), a.said())
    lab.check("the news is still there", "1 sign-outs wait" in a.said(), a.said())
    wiki.answer = 404
    wiki.open()
    lab.check("one that is being replaced, so that something else answers, is asked again", soon(lambda: "answers with 404" in a.said(), 60) and bea not in wiki.heard, a.said())
    wiki.answer = 503
    lab.check("and so is one that is not ready yet", soon(lambda: "answers with 503" in a.said(), 90) and bea not in wiki.heard, a.said())
    wiki.answer = 200
    lab.check("and hears it when it is", hears(bea, 330), a.said())
    lab.check("then nothing is left", soon(lambda: "NOT HEARD" not in a.do("app", "list")), a.do("app", "list"))
    # A backup, put back. Whoever came after it was made is not known.
    _, dora = comes("dora")
    a.stop()
    copy(a.home, lab.dir / "kept")
    lab.must("it starts again", a.start(), a.said())
    _, late = comes("eve")
    put_back(lab, a, lab.dir / "kept")
    lab.must("the backup starts", a.start(), a.said())
    lab.check("and says what it cannot know", "after this copy was made is not known here" in a.said(), a.said())
    a.do("user", "disable", "dora")
    a.do("user", "disable", "eve")
    lab.check("who was signed in when it was made is out", hears(dora), a.said())
    lab.check("who came later is not, as the guide says", late not in wiki.heard)
    a.do("user", "enable", "eve")
    # A second server. It has its own key and address, so it cannot speak for the first.
    # Below the first, because its ports would reach those that Linux hands out.
    b = Server(lab, "dc2", lab.offset - 250)
    lab.must("a second server joins", *b.join(a))
    b.settle(passkeys="true", openid="true")
    lab.must("and starts", b.start(), b.said())
    lab.must("it has the application", soon(lambda: "wiki" in b.do("app", "list")), b.said())
    _, eve = comes("eve")
    lab.check("each server lists its own sessions only", "sessions that this server knows  1" in a.do("app", "list") and "sessions that this server knows" not in b.do("app", "list"), a.do("app", "list") + b.do("app", "list"))
    a.stop()
    b.do("user", "disable", "eve")
    lab.check("while the first is away nobody tells the application", soon(lambda: "(userAccountControl)" in b.said()) and not hears(eve, 4) and "telling the application" not in b.said(), b.said())
    lab.must("the first comes back", a.start(), a.said())
    lab.check("and tells it as soon as it hears of the change", hears(eve, 60), a.said())
    # The way back: the older version leaves the records alone.
    b.stop()
    a.stop()
    a.program = FORGETFUL
    lab.check("the version of 30 December 2026 starts with a home that this one has used", a.start() and "wiki" in a.do("app", "list"), a.said())


def outage(lab):
    """Two applications that share an address, and the server that looks after it is lost."""
    a, b = Server(lab, "dc1", lab.offset), Server(lab, "dc2", lab.offset + 500)
    a.init()
    a.settle(passkeys="true", openid="true")
    lab.must("the first server starts", a.start(), a.said())
    lab.must("a second one joins", *b.join(a))
    b.settle(passkeys="true", openid="true")
    lab.must("and starts", b.start(), b.said())
    for who in ("ann", "bea", "cleo", "dora", "eve"):
        a.do("user", "add", who, given=ANN)
    # New certificates, one server at a time, as the guide says.
    in_step = lambda s: soon(lambda: "in step" in s.do("repl") and "refused" not in s.do("repl"), 40)
    for s, other in ((b, a), (a, b)):
        (s.home / "tls/applications.pem").write_text("kept\n")
        s.stop()
        said = s.do("new-certificate", "sso.corp.example.test")
        lab.check(f"{s.name} gets a new certificate with another name, and keeps what else is there", "sso.corp.example.test" in said and "id.corp.example.test" in said and (s.home / "tls/applications.pem").exists(), said)
        lab.must("and starts with it", s.start(), s.said())
        other.do("user", "set", "ann", f"description=after {s.name}")
        lab.check("both go on exchanging changes", soon(lambda: f"after {s.name}" in s.do("search", "(sAMAccountName=ann)", "description")) and in_step(s) and in_step(other), s.do("repl") + other.do("repl"))
    shared = f"https://id.corp.example.test:{a.port(10443)}"
    lab.check("without a shared address each application depends on its server, and the program says so", "Each one depends on the server" in a.do("app", "address"))
    said = a.do("app", "address", shared)
    lab.check("an address is set, and this server looks after it", "is looked after by this server" in said and "can look after it" in said, said)
    lab.check("the other one knows, and says that it could", soon(lambda: "looked after by dc1.corp.example.test" in b.do("app", "address") and "CANNOT" not in b.do("app", "address")), b.do("app", "address"))
    lab.check("it is a role like the others", soon(lambda: "web sign-in" in b.do("roles") and "web" in b.do("server", "list").splitlines()[0]), b.do("roles") + b.do("server", "list"))
    wiki, rota = WebApp(lab, lab.offset + 9443), WebApp(lab, lab.offset + 9444, "rota")
    trusted = b""
    for app in (wiki, rota):
        app.add_to(a)
        app.open()
        trusted += app.cert.read_bytes()
    for s in (a, b):
        (s.home / "tls/applications.pem").write_bytes(trusted)
    try:
        loses(lab, a, b, wiki, rota, shared)
    finally:
        wiki.close()
        rota.close()


def keys_at(s, shared=""):
    """The names of the keys that applications find there. An own address has only the server's own."""
    return [k["kid"] for k in Browser(s, shared).send("GET", "/openid/keys", None, {})[1].get("keys", [])]


def loses(lab, a, b, wiki, rota, shared):
    leads = [a]

    def comes(who, *apps, at=None):
        p = Browser(at or leads[0], shared)
        lab.must(f"{who} signs in", p.sign_in(who, ANN), p.problem + leads[0].said())
        sids = [p.visit(x) for x in apps]
        lab.must("and goes on to " + " and ".join(x.name for x in apps), all(sids) and p.issuer == shared, p.problem + leads[0].said())
        return p, sids

    def hears(app, sid, seconds=30):
        return soon(lambda: sid in app.heard, seconds) and (sid, shared) in app.told

    copied = lambda s, app, n: soon(lambda: s.do("app", "sessions", app).count("signed in 2") == n)
    lab.must("the second server has the applications", soon(lambda: "rota" in b.do("app", "list")), b.said())
    refused = Browser(b, shared)
    lab.check("applications find the other server's key there before that signs anything", soon(lambda: len(keys_at(a, shared)) == 2) and keys_at(a, shared) == keys_at(a) + keys_at(b) and len(keys_at(a)) == 1, f"{keys_at(a, shared)} {keys_at(b)}")
    lab.check("only one server answers at the address", not refused.sign_in("ann", ANN) and "Another server looks after this address" in refused.problem, refused.problem)
    ann, (ann_wiki, ann_rota) = comes("ann", wiki, rota)
    bea, (bea_wiki,) = comes("bea", wiki)
    lab.check("the other one has a copy of the sessions within seconds", copied(b, "wiki", 2) and copied(b, "rota", 1), b.do("app", "sessions", "wiki") + b.said())

    # Moved on purpose, and back again.
    lab.check("the address is moved to the second server", "web	moved here" in b.do("roles", "take", "web"), b.said() + a.said())
    lab.check("the first one stops at once", refused.server is b and not Browser(a, shared).sign_in("ann", ANN) and "does not look after" in a.said(), a.said())
    leads[0] = b
    ann.server = bea.server = b
    lab.check("somebody who was signed in signs out in the same browser", bea.sign_out() and hears(wiki, bea_wiki), bea.problem + b.said())
    lab.check("which says nothing about anybody else", ann_wiki not in wiki.heard and ann_rota not in rota.heard)
    _, (cleo_wiki,) = comes("cleo", wiki)
    lab.check("it goes back the same way", "web	moved here" in a.do("roles", "take", "web"), a.said() + b.said())
    leads[0] = a

    # A working day. One application is away, somebody signs in, and the server is lost the moment after that.
    dora, (dora_wiki, dora_rota) = comes("dora", wiki, rota)
    rota.close()
    lab.must("dora signs out while one application is away", dora.sign_out() and hears(wiki, dora_wiki), a.said())
    lab.check("the other server knows of the sign-out that still waits", soon(lambda: "ENDED" in b.do("app", "sessions", "rota")), b.do("app", "sessions", "rota"))
    a_reader = soon(lambda: "in step" in b.do("server", "list"))
    _, (eve_wiki,) = comes("eve", wiki)
    a.kill()
    good, said = b.run("roles", "take", "web")
    lab.check("the address does not move by itself, nor without saying that the other one is lost", not good and "dc1" in said and not Browser(b, shared).sign_in("bea", ANN), said)
    said = b.do("roles", "take", "all", "--seize")
    leads[0] = b
    lab.check("the lost server's key is not among them any more", soon(lambda: keys_at(b, shared) == keys_at(b)) and len(keys_at(b)) == 1, keys_at(b, shared))
    lab.check("taking all roles of a lost server takes this one too", a_reader and "web	seized" in said and "looks after " + shared in b.said(), said + b.said())
    lab.check("and it says how old its copy is", "it goes on with" in b.said() and "Whoever signed in after that is not known here" in b.said(), b.said())
    comes("bea", wiki, rota)
    # What was still to be told is told, and somebody who leaves during the outage is out of both.
    rota.open()
    lab.check("a sign-out from before the loss gets through from the second server", hears(rota, dora_rota, 60), b.said())
    b.do("user", "disable", "ann")
    lab.check("somebody who is disabled during the outage is out of both applications", hears(wiki, ann_wiki) and hears(rota, ann_rota), b.said())
    b.do("user", "disable", "eve")
    ann.server = b
    lab.check("and does not get back in", not ann.visit(wiki) and not ann.sign_in("ann", ANN), ann.problem)

    # The lost one comes back by mistake, while the other is away for a moment: it knows nothing of what has happened.
    b.stop()
    lab.must("the lost server is started by mistake", a.start(), a.said())
    lab.check("alone, it does not take up the address again", "has just started and is not sure" in (Browser(a, shared).ask("password", name="ann", password=ANN)[1].get("problem", "")) and not ann_try(a, shared), a.said())
    lab.check("and says so", "waits until it has heard from another one" in a.do("app", "address"), a.do("app", "address"))
    good, said = a.run("app", "address", "none", "--anyway")
    lab.check("nor can anybody take the address away there, from under the other", not good and "has not heard from another one" in said, said)
    lab.must("the second one is back", b.start(), b.said())
    lab.check("the first gives way", soon(lambda: "looked after by dc2.corp.example.test" in a.do("app", "address"), 60), a.do("app", "address") + a.said())
    lab.check("its key is back, because it has given way", soon(lambda: keys_at(b, shared) == keys_at(b) + keys_at(a), 60), f"{keys_at(b, shared)} {keys_at(a)}")
    lab.check("and exactly one of them answers", soon(lambda: Browser(b, shared).sign_in("bea", ANN), 60) and not Browser(a, shared).sign_in("bea", ANN), b.said() + a.said())
    lab.check("the one who was disabled gets in at neither", not ann_try(a, shared) and not ann_try(b, shared) and soon(lambda: not Browser(a).sign_in("ann", ANN)))
    lab.check("the session from its last moment is known to the second server now, and ended", hears(wiki, eve_wiki, 90), b.said() + a.said())
    # An application may hear of one twice, when the address moves between telling it and noting that down. That does no harm.
    lab.check("nobody else was signed out", set(wiki.heard) == {bea_wiki, dora_wiki, ann_wiki, eve_wiki} and set(rota.heard) == {ann_rota, dora_rota}, str(wiki.heard))
    lab.check("it can have the address back when somebody wants that", "web	moved here" in a.do("roles", "take", "web"), a.said() + b.said())
    lab.check("and still knows who is signed in", "cleo" in a.do("app", "sessions", "wiki"), a.do("app", "sessions", "wiki"))
    lab.check("no server is removed while it looks after the address", not b.run("server", "remove", "dc1")[0])
    good, said = a.run("app", "address", "https://sso.corp.example.test")
    lab.check("nor is it changed under them", not good and "take no notice" in said, said)
    good, said = a.run("app", "address", "none")
    lab.check("the address is not taken away while somebody is signed in by it", not good and "--anyway" in said, said)
    lab.check("nor led to a name that belongs to one server, or to nobody here", not a.run("app", "address", "https://dc2.corp.example.test")[0] and not a.run("app", "address", "https://id.example.org")[0] and shared in a.do("app", "address"))
    # Each takes over from the other in turn, and they meet only after that.
    a.kill()
    b.do("roles", "take", "web", "--seize")
    b.kill()
    # The later one counts, and the clock that decides has whole seconds.
    time.sleep(1.1)
    lab.must("the first one is started alone and takes over again", a.start() and "seized" in a.do("roles", "take", "web", "--seize"), a.said())
    lab.must("and the second one comes back", b.start(), b.said())
    again = Browser(a, shared)
    lab.check("people sign in at the first", soon(lambda: again.sign_in("bea", ANN), 60) and again.visit(wiki), again.problem)
    known = lambda s: sorted(s.do("app", "sessions", "wiki").splitlines())
    lab.check("and the second one has a copy of that", soon(lambda: known(a) == known(b) and "looked after by dc1" in b.do("app", "address"), 60), f"{known(a)} {known(b)}\n{a.said()}\n{b.said()}")
    # The way back.
    a.stop()
    b.stop()
    a.program = FORGETFUL
    lab.check("the version of 30 December 2026 starts with this home", a.start() and "rota" in a.do("app", "list"), a.said())


def ann_try(server, shared):
    return Browser(server, shared).sign_in("ann", ANN)


PARTS = {f.__name__: f for f in (one, two, back, snapshot, long, machine, lost, stranger, killed, full, away, three, holder, older, policies, applications, outage)}


def run(job):
    number, name = job
    # The last one goes below the others. Above them are the ports that Linux hands out.
    lab = Lab(name, int(os.environ.get("LIFECYCLE_OFFSET", "5040")) + 1005 * (-1 if name == "outage" else number))
    began = time.time()
    try:
        PARTS[name](lab)
    except Failed as e:
        lab.check("went on to the end", False, e)
    except Exception:
        lab.check("went on to the end", False, traceback.format_exc())
    finally:
        if lab.bad and os.environ.get("KEEP"):
            lab.lines.append(f"      kept in {lab.dir}")
            for s in lab.servers.values():
                s.kill()
        else:
            lab.close()
    lab.lines.append(f"{name}: {sum(x.startswith('ok') for x in lab.lines)} ok, {lab.bad} failed, {time.time() - began:.0f} s")
    return lab


def main():
    names = sys.argv[1:] or list(PARTS)
    if not NEW.exists() or not OLD_PROGRAM.exists() or not FORGETFUL.exists():
        sys.exit("Build both first: blood build bloodwood.main -o build/bloodwood && tests/lifecycle/old.sh")
    bad = 0
    with ThreadPoolExecutor(int(os.environ.get("JOBS", "3"))) as pool:
        for lab in pool.map(run, [(list(PARTS).index(n), n) for n in names]):
            print("\n".join(lab.lines), flush=True)
            bad += lab.bad
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
