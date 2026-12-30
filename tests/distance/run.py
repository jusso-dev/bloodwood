#!/usr/bin/env python3
"""Two servers with a long and bad line between them, and a working day on both sides.

    sudo tests/distance/run.py [--delay MS] [--loss PERCENT] [--rate RATE] [--day SECONDS] [--cut SECONDS] [--seed N] [--broken-join] [--must] [--keep]

Linux and root only: each server gets a network of its own (`ip netns`), and `tc netem` makes the line between them slow, lossy
or dead. The second server has a small disk of its own in memory, which gets full once. Nothing outside these is touched.
Everywhere else it says that it is skipped, which counts as a failure with --must.

People are added, changed, moved, disabled and deleted on both sides at once, and sign in on both. Then the line is cut, the
day goes on, and the line comes back. It measures how long the other side takes to hear of things, and compares every
object with every value at the end.
"""
import argparse, base64, json, os, pathlib, random, re, shutil, subprocess, sys, tempfile, threading, time

ROOT = pathlib.Path(__file__).resolve().parents[2]
PROGRAM = os.environ.get("BLOODWOOD", str(ROOT / "build/bloodwood"))
BASE = "DC=corp,DC=example,DC=test"
ADMIN, FIRST, SECOND = "Red-Gum-Sap-2027", "Gum-Nut-Harbour-2027", "Tall-Fern-Bark-2028"
sys.path.insert(0, str(ROOT / "tests/lifecycle"))


class Side:
    """One server in a network of its own."""

    def __init__(self, far, name, ip):
        self.far, self.name, self.ip, self.net = far, name, ip, f"bw{os.getpid()}-{name}"
        self.home = far.dir / f"disk-{name}" / name
        self.home.parent.mkdir()
        self.process = None

    def run(self, *cmd, given="", limit=900):
        try:
            r = subprocess.run(["ip", "netns", "exec", self.net, *map(str, cmd)], input=given, capture_output=True, text=True, timeout=limit, env=dict(os.environ, BLOODWOOD_SCHEMA=str(ROOT / "share/schema"), LDAPTLS_REQCERT="allow"))
        except subprocess.TimeoutExpired:
            return 124, "took too long"
        return r.returncode, r.stdout + r.stderr

    def bw(self, *args, given=""):
        code, said = self.run(PROGRAM, *args, "--home", self.home, given=given + "\n")
        return code == 0, said

    def ldif(self, text):
        return self.run("ldapmodify", "-Q", "-Y", "EXTERNAL", "-H", self.local, given=text)

    @property
    def local(self):
        return "ldapi://" + str(self.home / "ldapi").replace("/", "%2F")

    def signs_in(self, who, password):
        """Whether somebody can sign in here, and how long that took."""
        began = time.time()
        code, said = self.run("ldapwhoami", "-x", "-H", f"ldaps://{self.ip}:10636", "-D", f"{who}@corp.example.test", "-w", password, limit=30)
        return code == 0, time.time() - began, said

    def turns_away(self, who, password):
        """Whether this server runs and says no. One that does not answer is not one that keeps somebody out."""
        good, _, said = self.signs_in(who, password)
        return not good and "Invalid credentials" in said

    def settle(self, **settings):
        f = self.home / "bloodwood.conf"
        text = f.read_text()
        for k, v in settings.items():
            text, n = re.subn(rf"(?m)^{k} = .*$", f"{k} = {v}", text)
            text += "" if n else f"{k} = {v}\n"
        f.write_text(text)

    def start(self):
        self.log = open(self.home / "server.log", "a")
        self.process = subprocess.Popen(["ip", "netns", "exec", self.net, PROGRAM, "serve", "--home", str(self.home)], stdin=subprocess.DEVNULL, stdout=self.log, stderr=self.log)
        for _ in range(100):
            if (self.home / "ldapi").exists() and self.bw("roles")[0]:
                return True
            time.sleep(0.1)
        return False

    def stop(self):
        if self.process and self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(20)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait()
            self.log.close()

    def said(self):
        return (self.home / "server.log").read_text()

    def picture(self):
        """Every object with every value, by GUID."""
        out = {}
        for base in (BASE, f"CN=Configuration,{BASE}"):
            code, text = self.run("ldapsearch", "-Q", "-Y", "EXTERNAL", "-H", self.local, "-LLL", "-o", "ldif-wrap=no", "-b", base, "-s", "sub", "-E", "pr=500/noprompt", "-E", "!1.2.840.113556.1.4.417", "(objectClass=*)", "*", "+", "nTSecurityDescriptor")
            if code:
                raise SystemExit(f"cannot read {base} at {self.name}: {text[-300:]}")
            for entry in text.split("\n\n"):
                o = {}
                for line in entry.splitlines():
                    if line and not line.startswith("#"):
                        k, _, v = line.partition(":")
                        o.setdefault(k.lower(), []).append(v.strip())
                if "objectguid" in o:
                    out[o["objectguid"][0]] = {k: sorted(v) for k, v in o.items()}
        return out


class Far:
    def __init__(self, how):
        self.how, self.dir, self.bad, self.lock = how, pathlib.Path(tempfile.mkdtemp(prefix="bwfar.")), 0, threading.Lock()
        self.a, self.b = Side(self, "dc1", "10.77.0.1"), Side(self, "dc2", "10.77.0.2")
        self.sides = (self.a, self.b)
        self.nets, self.disk = [], None

    def say(self, text):
        with self.lock:
            print(f"{time.strftime('%H:%M:%S')}  {text}", flush=True)

    def check(self, what, good, said=""):
        with self.lock:
            print(f"{'ok   ' if good else 'FAIL '} {what}", flush=True)
            if not good:
                self.bad += 1
                print("      " + "\n      ".join(str(said).splitlines()[-14:]), flush=True)
        return good

    # The line.

    def wire(self):
        sh = lambda c: subprocess.run(c, shell=True, check=True)
        for s in self.sides:
            sh(f"ip netns add {s.net}")
            self.nets.append(s.net)
        sh(f"ip link add bw0 netns {self.a.net} type veth peer name bw0 netns {self.b.net}")
        for s in self.sides:
            sh(f"ip -n {s.net} addr add {s.ip}/24 dev bw0; ip -n {s.net} link set bw0 up; ip -n {s.net} link set lo up")

    def netem(self, how):
        for s in self.sides:
            subprocess.run(["tc", "-n", s.net, "qdisc", "replace", "dev", "bw0", "root", "netem", *how.split()], check=True)

    def slow(self):
        h = self.how
        self.netem(f"delay {h.delay / 2}ms {h.delay / 20}ms loss {h.loss}% rate {h.rate}")

    def cut(self):
        self.netem("loss 100%")

    def sent(self, side):
        """Bytes that a server has put on the line since it was last made slow or cut."""
        said = subprocess.run(["tc", "-n", side.net, "-s", "qdisc", "show", "dev", "bw0"], capture_output=True, text=True).stdout
        return int(re.search(r"Sent (\d+) bytes", said).group(1))

    def close(self):
        for s in self.sides:
            s.stop()
        for n in self.nets:
            subprocess.run(["ip", "netns", "del", n], capture_output=True)
        if self.disk and not self.how.keep:
            subprocess.run(["umount", str(self.disk)])
        if not self.how.keep:
            shutil.rmtree(self.dir, ignore_errors=True)
        else:
            print("kept in", self.dir)

    def set_up(self):
        a, b = self.a, self.b
        self.wire()
        subprocess.run(["mount", "-t", "tmpfs", "-o", "size=96m,mode=700", "bloodwood-test", str(b.home.parent)], check=True)
        self.disk = b.home.parent
        good, said = a.bw("init", "--domain", "corp.example.test", "--netbios", "CORP", "--host", "dc1", "--address", a.ip, given=ADMIN)
        assert good, said
        a.settle(listen="0.0.0.0", web_services="false")
        assert a.start(), a.said()
        # Joining is done over the same line, because that is where the second server stands.
        self.slow()
        join = lambda: b.bw("join", "--server", "dc1.corp.example.test", "--address", f"{a.ip}:10636", "--ca", a.home / "tls/ca.pem", "--host", "dc2", "--own-address", b.ip, given=ADMIN)
        if self.how.broken_join:
            threading.Timer(12, self.cut).start()
            good, said = join()
            self.check("a join that breaks off says so, and what to do", not good and "server remove" in said and not b.home.exists(), said)
            self.slow()
            good, said = a.bw("server", "remove", "dc2")
            self.check("what it has left behind is removed", good, said)
        began = time.time()
        good, said = join()
        self.check(f"a server joins over the long line, in {time.time() - began:.0f} s", good, said)
        b.settle(listen="0.0.0.0", web_services="false")
        assert b.start(), b.said()

    # What takes how long.

    def until(self, what, seconds, step=0.15):
        """Seconds until something is so, or None."""
        began = time.time()
        while time.time() - began < seconds:
            if what():
                return time.time() - began
            time.sleep(step)
        return None


def quantiles(list_):
    s = sorted(list_)
    return f"half within {s[len(s) // 2]:.1f} s, the slowest {s[-1]:.1f} s, of {len(s)}" if s else "none"


class Day(threading.Thread):
    """Somebody at work on one side."""

    def __init__(self, far, side, seconds, seed, cut=False):
        super().__init__(daemon=True)
        self.cut = cut
        self.far, self.side, self.seconds, self.r, self.seed = far, side, seconds, random.Random(seed), seed
        self.done, self.failed, self.slowest, self.logins, self.refused = {}, [], 0.0, 0, []
        self.mine = []

    def did(self, what, good, said=""):
        self.done[what] = self.done.get(what, 0) + 1
        if not good:
            self.failed.append(f"{what}: {said.strip()[-160:]}")

    def run(self):
        s, r, end, n = self.side, self.r, time.time() + self.seconds, 0
        while time.time() < end:
            n += 1
            kind = r.choice(["add", "add", "title", "title", "both", "group", "password", "off", "move", "delete", "signin", "signin", "signin"])
            who = r.choice(self.mine) if self.mine else None
            if kind == "add" or not who:
                name = f"{s.name}p{self.seed}x{n}"
                good, said = s.bw("user", "add", name, "--name", f"Person no{self.seed}x{n} of {s.name}", "--ou", r.choice(OUS), "--mail", f"{name}@corp.example.test", given=FIRST)
                # Numbers for new accounts come over the line. A server that has used up its stock has to say so.
                if not good and self.cut and s is self.far.b and "run out of RIDs" in said:
                    self.did("people not added, because the numbers for new accounts were used up", True)
                else:
                    self.did("people added", good, said)
                if good:
                    self.mine.append(name)
            elif kind == "title":
                self.did("titles changed", *s.bw("user", "set", who, f"title=Number {n}", f"telephoneNumber=+61 {n}"))
            elif kind == "both":
                # Both sides change the same people.
                self.did("changes to people whom both sides change", *s.bw("user", "set", f"shared{r.randrange(6)}", f"title={s.name} {n}"))
            elif kind == "group":
                good, said = s.bw("group", "add-member", r.choice(["Crew", "Office"]), who)
                self.did("members added to a group that both sides use", good or "already has this value" in said, said)
            elif kind == "password":
                self.did("passwords reset", *s.bw("user", "password", who, given=SECOND if n % 2 else FIRST))
            elif kind == "off":
                self.did("accounts switched off", *s.bw("user", "disable", who))
                self.mine.remove(who)
            elif kind == "move":
                code, said = s.run(PROGRAM, "user", "show", who, "--home", s.home)
                dn = said.splitlines()[0] if code == 0 else ""
                self.did("people moved", *(lambda c: (c[0] == 0, c[1]))(s.ldif(f"dn: {dn}\nchangetype: modrdn\nnewrdn: {dn.split(',')[0]}\ndeleteoldrdn: 1\nnewsuperior: {r.choice(OUS)}\n")))
            elif kind == "delete" and len(self.mine) > 5:
                self.did("people deleted", *s.bw("user", "delete", who))
                self.mine.remove(who)
            else:
                good, took, said = s.signs_in(f"shared{r.randrange(6)}", FIRST)
                self.logins += 1
                self.slowest = max(self.slowest, took)
                if not good:
                    self.refused.append(said.strip()[-120:])
            time.sleep(r.uniform(0.1, 1.2))


OUS = [f"OU={o},{BASE}" for o in ("North", "South", "West")]


def lags(far, count, here, there, label):
    """How long the other side takes to hear of an ordinary change, a new password and somebody who is disabled."""
    seen, out, new = [], [], []
    for i in range(count):
        who = f"probe{label}{i}"
        good, said = here.bw("user", "add", who, given=FIRST)
        assert good, said
        t = far.until(lambda: there.bw("user", "show", who)[0], 60)
        seen.append(t if t is not None else 60.0)
        assert far.until(lambda: there.signs_in(who, FIRST)[0], 30) is not None, f"{who} never came to {there.name}"
        here.bw("user", "password", who, given=SECOND)
        t = far.until(lambda: there.signs_in(who, SECOND)[0], 60, 0.05)
        new.append(t if t is not None else 60.0)
        here.bw("user", "disable", who)
        t = far.until(lambda: there.turns_away(who, SECOND), 60, 0.05)
        out.append(t if t is not None else 60.0)
    return seen, new, out


def repl(side):
    return next((l for l in side.bw("repl")[1].splitlines() if l.startswith("pulls from")), "nothing")


def gives(side):
    return next((l for l in side.bw("repl")[1].splitlines() if l.startswith("gives to")), "nothing")


def files(far, a, b, most):
    """A large file goes over the line for a while. Somebody who is disabled meanwhile must not be able to sign in until it is there."""
    a.bw("user", "add", "early", given=FIRST)
    far.check("early can sign in at the other side first", far.until(lambda: b.signs_in("early", FIRST)[0], 60) is not None, b.said())
    scripts = lambda s: s.home / "sysvol/corp.example.test/scripts/large.bin"
    scripts(a).parent.mkdir(parents=True, exist_ok=True)
    before, body = far.sent(a), random.Random(5).randbytes(2_000_000)
    scripts(a).write_bytes(body)
    under_way = far.until(lambda: far.sent(a) - before > 200_000, 90)
    a.bw("user", "disable", "early")
    t = far.until(lambda: b.turns_away("early", FIRST), 60, 0.05)
    there = scripts(b).exists()
    # The line is shared with the file, so there is twice the time.
    far.check(f"somebody who is disabled while a large file is copied is out on the other side in {t or 0:.1f} s, long before the file is there", under_way is not None and t is not None and t < 2 * most and not there, f"under way {under_way}, out {t}, file there {there}")
    t = far.until(lambda: scripts(b).exists() and scripts(b).read_bytes() == body, 600, 1)
    far.check(f"and the file arrives whole, {t or 0:.0f} s later", t is not None, b.said())


def full(far, a, b, most):
    """The other server's disk is full: it hears of everything and can keep nothing."""
    a.bw("user", "add", "unlucky", given=FIRST)
    far.check("unlucky can sign in at the other side first", far.until(lambda: b.signs_in("unlucky", FIRST)[0], 60) is not None, b.said())
    filler = b.home.parent / "filler"
    with open(filler, "wb", buffering=0) as f:
        try:
            while True:
                f.write(bytes(65536))
        except OSError:
            pass
    try:
        # More than fits into what is left of a block that is there already.
        for i in range(3):
            a.bw("user", "set", "unlucky", f"info={'x' * 6000}{i}")
        a.bw("user", "disable", "unlucky")
        t = far.until(lambda: "asks but does not take them since" in gives(a), 90, 1)
        far.check(f"a server whose disk is full is seen from the other side, after {t or 0:.0f} s", t is not None, gives(a) + "\n" + b.said())
        far.check("and says so itself", "failed: " in repl(b), repl(b))
    finally:
        filler.unlink()
    t = far.until(lambda: b.turns_away("unlucky", FIRST), 90)
    far.check(f"with room on the disk again it catches up by itself, in {t or 0:.0f} s", t is not None, b.said())
    far.check("and is in step", far.until(lambda: "asks but" not in gives(a) and "in step" in repl(b), 60, 1) is not None, gives(a) + "\n" + repl(b))


def main():
    p = argparse.ArgumentParser()
    for name, default in (("delay", 300), ("loss", 2.0), ("day", 90), ("cut", 75), ("seed", 1), ("probes", 5)):
        p.add_argument(f"--{name}", type=type(default), default=default)
    p.add_argument("--rate", default="2mbit")
    p.add_argument("--broken-join", action="store_true", help="break the line during the first try to join, which takes a minute more")
    p.add_argument("--must", action="store_true", help="fail where this cannot run")
    p.add_argument("--keep", action="store_true")
    how = p.parse_args()
    if sys.platform != "linux" or os.geteuid() != 0 or not shutil.which("tc"):
        print("skipped: this needs Linux, root and tc (iproute2)")
        return int(how.must)
    probe = f"bw{os.getpid()}-try"
    if subprocess.run(f"ip netns add {probe} || exit 1; tc -n {probe} qdisc add dev lo root netem delay 1ms; r=$?; ip netns del {probe}; exit $r", shell=True, capture_output=True).returncode:
        print("skipped: this system does not let networks be made, or has no netem")
        return int(how.must)
    from lab import differences
    from run import OWN
    far = Far(how)
    a, b = far.sides
    try:
        far.set_up()
        far.say(f"the line: {how.delay} ms there and back, {how.loss} % lost each way, {how.rate}")
        for o in ("North", "South", "West"):
            a.bw("ou", "add", o)
        for g in ("Crew", "Office"):
            a.bw("group", "add", g)
        for i in range(6):
            a.bw("user", "add", f"shared{i}", given=FIRST)
        # The new password is tried until it counts. That would lock the account.
        good, said = a.bw("policy", "set", "lockout-threshold=0")
        assert good, said
        far.check("the second server has the people to begin with", far.until(lambda: b.signs_in("shared5", FIRST)[0], 60) is not None, b.said())

        for x, y, label in ((a, b, "a"), (b, a, "b")):
            seen, new, out = lags(far, how.probes, x, y, label)
            far.say(f"from {x.name} to {y.name}: a new account {quantiles(seen)}")
            far.say(f"from {x.name} to {y.name}: a new password {quantiles(new)}")
            far.say(f"from {x.name} to {y.name}: somebody who is disabled {quantiles(out)}")
            far.check(f"what is changed at {x.name} is at {y.name} within the interval and some seconds", max(seen) < 25, seen)
            # A connection takes some ten turns on the line, and what is lost is sent again a second or more later.
            most = 10 if how.delay <= 300 and how.loss <= 2 else 30
            far.check(f"a new password from {x.name} counts at {y.name} within {most} s", max(new) < most, new)
            far.check(f"somebody who is disabled at {x.name} is out at {y.name} within {most} s", max(out) < most, out)

        work = lambda seconds, seed, cut=False: [Day(far, s, seconds, how.seed * 100 + seed + i, cut) for i, s in enumerate(far.sides)]
        def together(days):
            for d in days:
                d.start()
            return days
        def finish(days, when):
            for d in days:
                d.join()
                far.say(f"{d.side.name} {when}: " + ", ".join(f"{n} {k}" for k, n in sorted(d.done.items())) + f"; {d.logins} sign-ins, the slowest {d.slowest:.1f} s")
                far.check(f"everything that was done at {d.side.name} {when} was taken", not d.failed, "\n".join(d.failed))
                far.check(f"everybody could sign in at {d.side.name} {when}", not d.refused, "\n".join(d.refused))
        finish(together(work(how.day, 1)), "with the long line")

        files(far, a, b, most)
        full(far, a, b, most)

        b.bw("user", "add", "leaver", given=FIRST)
        far.check("leaver can sign in at both sides first", far.until(lambda: a.signs_in("leaver", FIRST)[0], 60) is not None, a.said())
        far.say(f"the line is cut for {how.cut} s")
        far.cut()
        began = time.time()
        a.bw("user", "disable", "leaver")
        days = together(work(max(how.cut - 5, 5), 3, True))
        noticed = far.until(lambda: "last heard from" in repl(b), how.cut)
        far.say(f"dc2 says after {noticed:.0f} s: {repl(b)}" if noticed else f"dc2 STILL SAYS: {repl(b)}")
        if how.cut >= 75:
            far.check("a server says within a minute that it does not hear from the other", noticed is not None and noticed < 60, repl(b))
        finish(days, "without a line")
        time.sleep(max(0, how.cut - (time.time() - began)))
        far.check("without a line the other side cannot know who was disabled", b.signs_in("leaver", FIRST)[0])
        far.slow()
        far.say("the line is back")
        t = far.until(lambda: b.turns_away("leaver", FIRST), 300)
        # Everything since the cut comes in one piece, and this person with it. After an hour that is a minute's worth.
        far.check(f"somebody who was disabled meanwhile is out on the other side {t or 0:.0f} s after the line is back", t is not None and t < 60 + how.cut / 30, b.said())
        left = []
        def same():
            left[:] = differences(a.picture(), b.picture(), OWN)
            return not left
        t = far.until(same, 300, 2)
        far.check(f"both sides hold the same {t or 0:.0f} s after that, {len(a.picture())} objects with every value", t is not None, "\n".join(left))
        far.check("and both say so", all("in step" in repl(s) for s in far.sides), "\n".join(repl(s) for s in far.sides))
        sids = [o["objectsid"][0] for o in a.picture().values() if "objectsid" in o]
        far.check("no two accounts have one security identifier", len(sids) == len(set(sids)))
    finally:
        far.close()
    print(f"{'failed: ' + str(far.bad) if far.bad else 'passed'}")
    return 1 if far.bad else 0


if __name__ == "__main__":
    sys.exit(main())
