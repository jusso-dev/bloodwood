#!/usr/bin/env python3
"""Run the steps in the documentation against real servers, so that they stay true.

    tests/docs/run.py [PAGE...]        for example: tests/docs/run.py docs/guide/setup.md

A block that starts with ```sh is run, in the order of the page. ```sh background is left running, and
```sh skip is not run. Each page gets its own folder and server, on loopback and high ports.
DOCS_OFFSET moves the ports. Build build/bloodwood first.

It also checks that links between the pages lead somewhere, and that docs/guide/setup.md lists every
setting with its default.
"""
import os
import pathlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = pathlib.Path(__file__).resolve().parents[2]
GUIDE = ROOT / "docs" / "guide"
LIMIT = 240
# Every port stays under 32768, where Linux starts to take ports for outgoing connections. A server
# whose port was taken that way would not start, now and then.
BASE = int(os.environ.get("DOCS_OFFSET", "11000"))
FENCE = re.compile(r"^( *)(`{3,})(.*)$")

# Adds the page's own offset to the ports of every server that it makes.
WRAPPER = """#!/bin/bash
args=("$@")
if [ "${1:-}" = init ] || [ "${1:-}" = join ]; then
    found=
    for i in "${!args[@]}"; do
        if [ "${args[$i]}" = --port-offset ]; then args[i+1]=$((args[i+1] + DOCS_OFFSET)); found=1; fi
    done
    [ -n "$found" ] || args+=(--port-offset "$DOCS_OFFSET")
fi
exec "$REAL" "${args[@]}"
"""


def blocks(text):
    """Each fenced block, as what follows the fence and the lines inside."""
    kind, indent, ticks, lines = None, 0, 0, []
    for line in text.splitlines():
        m = FENCE.match(line)
        if m and kind is None:
            kind, indent, ticks, lines = m[3].strip(), len(m[1]), len(m[2]), []
        elif m and len(m[2]) >= ticks and not m[3].strip():
            yield kind, "\n".join(lines)
            kind = None
        elif kind is not None:
            lines.append(line[indent:])
    if kind is not None:
        raise SystemExit(f"a block that starts with ```{kind} never ends")


def script(page):
    """The page's steps as one shell script."""
    out = ["set -euo pipefail"]
    if page.name != "setup.md":
        # The other pages start where that one ends.
        out.append("echo 'Red-Gum-Sap-2027' | bloodwood init --domain corp.example.test")
        out.append(background("bloodwood serve"))
    steps = 0
    for kind, body in blocks(page.read_text()):
        if kind == "sh":
            out.append(body)
            steps += 1
        elif kind.startswith("sh background"):
            out.append(background(body))
            steps += 1
    return "\n".join(out) + "\n", steps


def background(command):
    home = re.search(r"--home (\S+)", command)
    home = home[1] if home else '"$BLOODWOOD_HOME"'
    return (f"{command} >> server.log 2>&1 &\necho $! >> pids\n"
            f"for _ in $(seq 1 150); do [ -S {home}/ldapi ] && break; kill -0 $! || break; sleep 0.2; done; [ -S {home}/ldapi ]")


def run(job):
    number, page = job
    text, steps = script(page)
    name = page.relative_to(ROOT)
    if not steps:
        return f"ok    {name}: nothing to run", True
    # A socket's path can have about 100 characters, so the folder needs a short name.
    work = pathlib.Path(tempfile.mkdtemp(prefix="bwdocs.", dir="/tmp"))
    try:
        (work / "bin").mkdir()
        tool = work / "bin" / "bloodwood"
        tool.write_text(WRAPPER)
        tool.chmod(0o755)
        env = dict(os.environ, PATH=f"{work}/bin:{os.environ['PATH']}", REAL=str(ROOT / "build" / "bloodwood"),
                   DOCS_OFFSET=str(BASE + 20 * number), BLOODWOOD_HOME="lab", BLOODWOOD_SCHEMA=str(ROOT / "share" / "schema"))
        with open(work / "out", "w") as out:
            shell = subprocess.Popen(["bash", "-x", "-c", text], cwd=work, env=env, stdin=subprocess.DEVNULL, stdout=out, stderr=out, start_new_session=True)
            try:
                code = shell.wait(LIMIT)
            except subprocess.TimeoutExpired:
                code = f"no end after {LIMIT} seconds"
                # The page has a process group of its own, so this reaches what hangs and nothing else.
                os.killpg(shell.pid, signal.SIGTERM)
                shell.wait()
        if code == 0:
            return f"ok    {name}: {steps} blocks", True
        # A server that could not start says so in its own log.
        said = [x for x in (work / "out").read_text(errors="replace").splitlines() if not x.startswith(WAITING)][-12:]
        log = work / "server.log"
        said += ["server.log:"] + log.read_text(errors="replace").splitlines()[-4:] if log.exists() else []
        return "\n".join([f"FAIL  {name}: {code}"] + ["      " + x for x in said]), False
    finally:
        # Only the servers that this page started.
        for pid in (work / "pids").read_text().split() if (work / "pids").exists() else []:
            try:
                os.kill(int(pid), signal.SIGTERM)
            except ProcessLookupError:
                pass
        shutil.rmtree(work, ignore_errors=True)


# What the shell prints while it waits for a server.
WAITING = ("+ for _ in", "+ sleep 0.2", "+ kill -0", "+ '[' -S")


def anchor(heading):
    return re.sub(r"[^\w\- ]", "", re.sub(r"`|\[([^\]]*)\]\([^)]*\)", r"\1", heading).lower()).replace(" ", "-")


def broken_links():
    bad = []
    for page in [ROOT / "README.md", ROOT / "ARCHITECTURE.md", *(ROOT / "docs").glob("*.md"), *GUIDE.glob("*.md")]:
        prose = re.sub(r"(?ms)^ *```.*?^ *```", "", page.read_text())
        for link in re.findall(r"\]\(([^)\s]+)\)", prose):
            if re.match(r"\w+:", link):
                continue
            path, _, where = link.partition("#")
            to = (page.parent / path).resolve() if path else page
            if not to.exists():
                bad.append(f"{page.relative_to(ROOT)}: {link} leads nowhere")
            elif where and to.suffix == ".md" and where not in {anchor(h) for h in re.findall(r"(?m)^#+ (.*)$", to.read_text())}:
                bad.append(f"{page.relative_to(ROOT)}: {link} names no heading")
    return bad


def missing_settings():
    """Every line of the settings template, against the table in the guide."""
    source = (ROOT / "app" / "settings.blood").read_text()
    template = source[source.index('TEMPLATE: str = r"'):source.index('\npub fn read_settings')]
    table = {}
    for row in re.findall(r"(?m)^\| (`\w+`(?:, `\w+`)*) \| (.*?) \|", (GUIDE / "setup.md").read_text()):
        values = re.findall(r"`([^`]*)`", row[1])
        for i, name in enumerate(re.findall(r"`(\w+)`", row[0])):
            table[name] = values[i] if i < len(values) else row[1]
    bad = []
    for name, value in re.findall(r"(?m)^(\w+) = (.*)$", template):
        if table.get(name) != value:
            bad.append(f"docs/guide/setup.md: {name} is {value} in a new settings file, and the page says {table.get(name)}")
    # Settings that the file only shows as a comment have no value until somebody gives one.
    for name in re.findall(r"(?m)^# (\w+) = ", template):
        if table.get(name) != "none":
            bad.append(f"docs/guide/setup.md: {name} is not set in a new settings file, and the page says {table.get(name)}")
    return bad


def main():
    pages = [pathlib.Path(p).resolve() for p in sys.argv[1:]] or sorted(GUIDE.glob("*.md"))
    fine = True
    for name, bad in [("links", broken_links()), ("settings", missing_settings())]:
        print(f"ok    {name}" if not bad else "\n".join("FAIL  " + b for b in bad))
        fine = fine and not bad
    with ThreadPoolExecutor(4) as pool:
        for text, good in pool.map(run, enumerate(pages)):
            print(text, flush=True)
            fine = fine and good
    sys.exit(0 if fine else 1)


main()
