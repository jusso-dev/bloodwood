"""Follow changes in the directory with ldap3: DirSync searches and change notifications."""
import sys, time
from ldap3 import ASYNC, BASE, LEVEL, SUBTREE, MODIFY_ADD, MODIFY_DELETE, MODIFY_REPLACE, Connection, Server, Tls
from ldap3.protocol.microsoft import dir_sync_control, extended_dn_control, persistent_search_control
from ldap3.protocol.rfc4511 import LDAPOID
import ssl

B = "DC=corp,DC=example,DC=test"
U = "CN=Users," + B
O = "OU=Watched," + B
ADMIN = "administrator@corp.example.test", sys.argv[1]
ANN = "ann@corp.example.test", "New-Gum-Leaf-99"
server = Server("ldaps://127.0.0.1", get_info=None, tls=Tls(validate=ssl.CERT_NONE))
fails = 0


def check(name, ok, detail=""):
    global fails
    print(("ok    " if ok else "FAIL  ") + name + ("" if ok else f"\n      {detail}"), flush=True)
    fails += not ok


def connect(who, **more):
    return Connection(server, *who, auto_bind=True, check_names=False, **more)


def entries(response):
    return {e["dn"]: {k: v for k, v in e["raw_attributes"].items()} for e in response or [] if e["type"] == "searchResEntry"}


admin, ann = connect(ADMIN), connect(ANN)


def sync(cookie=b"", attrs=("*",), who=admin, base=B, what="(objectClass=*)", ex=False, **flags):
    """One round: every page until the server says there is no more."""
    out, pages = {}, 0
    while True:
        ask = dir_sync_control(True, flags.get("own", False), flags.get("parents", False), False, flags.get("values", False), flags.get("size", 0), cookie)
        if ex:
            ask["controlType"] = LDAPOID("1.2.840.113556.1.4.2090")
        who.search(base, what, SUBTREE, attributes=list(attrs), size_limit=flags.get("limit", 0), controls=[ask] + flags.get("also", []))
        r = who.result
        if r["result"] != 0:
            return r["result"], r["message"], cookie
        pages += 1
        c = r["controls"]["1.2.840.113556.1.4.841"]["value"]
        cookie = c["cookie"]
        flags.setdefault("order", []).extend(e["dn"] for e in who.response if e["type"] == "searchResEntry")
        out.update(entries(who.response))
        if not c["more_results"]:
            return out, pages, cookie


def change(dn, **what):
    admin.modify(dn, {k: [v] for k, v in what.items()})
    assert admin.result["result"] == 0, admin.result


admin.add(O, "organizationalUnit")
for n in ("banksia", "grevillea"):
    admin.add(f"CN={n},{O}", "user", {"sAMAccountName": n, "description": "first"})

everything, _, cookie = sync()
b = everything.get(f"CN=banksia,{O}", {})
check("the first DirSync search gives everything", len(everything) > 50 and b.get("description") == [b"first"] and U in everything, (len(everything), b))
check("each entry has its GUIDs and instance type", {"objectGUID", "instanceType", "parentGUID", "name"} <= set(b), b)
check("passwords are not in it", not any(k.lower() in ("unicodepwd", "supplementalcredentials", "ntpwdhistory") for e in everything.values() for k in e))
again, _, cookie = sync(cookie)
check("with the cookie there is nothing new", again == {}, again)

change(f"CN=banksia,{O}", description=(MODIFY_REPLACE, ["second"]))
change("CN=staff," + U, member=(MODIFY_ADD, [f"CN=banksia,{O}"]))
before = cookie
got, _, cookie = sync(cookie)
check("then only what changed", set(got) == {f"CN=banksia,{O}", "CN=staff," + U} and set(got[f"CN=banksia,{O}"]) == {"description", "objectGUID", "instanceType"}, got)
check("a changed link comes with all its values", len(got["CN=staff," + U].get("member", [])) == 2, got["CN=staff," + U])
got, _, _ = sync(before, values=True)
s = got.get("CN=staff," + U, {})
check("or only the one that was added", s.get("member;range=1-1") == [f"CN=banksia,{O}".encode()] and "member" not in s, s)
got, _, _ = sync(before, attrs=("description",))
check("the attribute list picks the objects too", set(got) == {f"CN=banksia,{O}"}, got)
got, _, _ = sync(before, attrs=("*", "description"))
check("and an asterisk next to a name does not count", set(got) == {f"CN=banksia,{O}"}, got)
got, _, _ = sync(before, attrs=("description", "sAMAccountName;dirSyncAlwaysReturn"), ex=True)
check("the newer control also gives chosen values that did not change", got.get(f"CN=banksia,{O}", {}).get("sAMAccountName") == [b"banksia"] and len(got) == 1, got)

change("CN=staff," + U, member=(MODIFY_DELETE, [f"CN=banksia,{O}"]))
change(f"CN=banksia,{O}", description=(MODIFY_DELETE, []))
admin.modify_dn(f"CN=grevillea,{O}", "CN=grevillea", new_superior=U)
admin.delete(f"CN=banksia,{O}")
got, _, _ = sync(cookie, values=True)
s = got.get("CN=staff," + U, {})
check("a removed value is marked as removed", len(s.get("member;range=0-0", [])) == 1 and "member;range=1-1" not in s, s)
check("a moved object has its new parent", got.get(f"CN=grevillea,{U}", {}).get("parentGUID") == everything[U]["objectGUID"], got)
gone = [e for dn, e in got.items() if "DEL:" in dn]
check("a deleted object says so", len(gone) == 1 and gone[0].get("isDeleted") == [b"TRUE"] and gone[0]["objectGUID"] == b["objectGUID"], gone)
got, _, cookie = sync(cookie, also=[extended_dn_control(False, False)])
check("names can carry the GUID", all(dn.startswith("<GUID=") for dn in got) and got, list(got)[:3])
admin.add(f"CN=clear,{O}", "contact", {"description": "x"})
_, _, cookie = sync(cookie)
change(f"CN=clear,{O}", description=(MODIFY_DELETE, []))
got, _, cookie = sync(cookie)
check("an attribute without values any more comes back empty", "description" in got.get(f"CN=clear,{O}", {}) and not got[f"CN=clear,{O}"]["description"], got)

paged, pages, late = sync(limit=40)
check("a long answer comes in pages that add up", pages > 2 and len(paged) >= len(everything), (pages, len(paged), len(everything)))
# An organizational unit that is younger than what is in it.
admin.add(f"CN=early,{O}", "contact")
admin.add(f"OU=Late,{O}", "organizationalUnit")
admin.modify_dn(f"CN=early,{O}", "CN=early", new_superior=f"OU=Late,{O}")
order = []
sync(cookie, order=order)
first = []
sync(cookie, order=first, parents=True)
late, early = f"OU=Late,{O}", f"CN=early,OU=Late,{O}"
check("parents come first when asked", order.index(early) < order.index(late) and first.index(late) < first.index(early), (order, first))

r = sync(base=U)
check("a search below the head of a naming context is refused", r[0] == 50, r)
r = sync(base=U, own=True)
check("and with the caller's own rights it is refused in another way", r[0] == 53, r)
r = sync(who=ann)
check("without the right to replicate it is refused", r[0] == 50, r)
r = sync(who=ann, base="CN=Configuration," + B, cookie=cookie, own=True)
check("a cookie from another naming context is refused", r[0] == 2 and "0000203D" in r[1], r)
r = sync(cookie=b"nonsense")
check("and so is a broken one", r[0] == 2, r)
admin.modify(O, {"gPOptions": [(MODIFY_REPLACE, [1])]})
mine, _, _ = sync(who=ann, own=True)
check("with the caller's own rights it gives what the caller may read", "nTSecurityDescriptor" in everything[U] and U in mine and "nTSecurityDescriptor" not in mine[U], mine.get(U))
check("which leaves deleted objects out", mine and not any("DEL:" in dn for dn in mine), list(mine)[:5])

# Change notifications. Give the server time to handle a request, because it does not answer it.
listen = connect(ADMIN, client_strategy=ASYNC)
heard = {}


def watch(conn, base, scope, attrs, what="(objectClass=*)"):
    with conn.strategy.async_lock:
        n = conn.search(base, what, scope, attributes=attrs, controls=[persistent_search_control()])
    time.sleep(0.3)
    return n


def news(conn, n, count, seconds=4):
    """Entries that arrived for request `n`, waiting until there are `count` of them."""
    end = time.time() + seconds
    while time.time() < end and len(conn.strategy._responses.get(n) or []) < count:
        time.sleep(0.05)
    got = list(conn.strategy._responses.get(n) or [])
    conn.strategy._responses[n] = []
    return got


ou = watch(listen, O, LEVEL, ["objectGUID", "isDeleted", "description"])
one = watch(listen, f"CN=clear,{O}", BASE, ["cn"])
everyone = watch(listen, B, SUBTREE, ["cn"])
check("a search for changes gives nothing at first", not news(listen, ou, 1, 0.5))
change(f"CN=clear,{O}", description=(MODIFY_REPLACE, ["news"]))
a, c, e = news(listen, ou, 1), news(listen, one, 1), news(listen, everyone, 1)
check("a change is sent to every search that covers it", [len(x) for x in (a, c, e)] == [1, 1, 1] and a[0]["raw_attributes"]["description"] == [b"news"], (a, c, e))
change("CN=staff," + U, description=(MODIFY_REPLACE, ["elsewhere"]))
check("a change outside the scope is not", len(news(listen, everyone, 1)) == 1 and not news(listen, ou, 1, 0.5))
admin.add(f"CN=new,{O}", "contact")
check("a new object is news", [x["dn"] for x in news(listen, ou, 1)] == [f"CN=new,{O}"])
admin.modify_dn(f"CN=new,{O}", "CN=new", new_superior=U)
check("so is one that moves away", [x["dn"] for x in news(listen, ou, 1)] == [f"CN=new,{U}"])
admin.delete(f"CN=clear,{O}")
x = news(listen, ou, 1)
check("and one that is deleted, marked as such", len(x) == 1 and x[0]["raw_attributes"].get("isDeleted") == [b"TRUE"] and "DEL:" in x[0]["dn"], x)
listen.abandon(ou)
time.sleep(0.3)
admin.add(f"CN=quiet,{O}", "contact")
check("an abandoned search hears nothing more", not news(listen, ou, 1, 0.7) and len(news(listen, everyone, 1)) >= 1)

bad = connect(ADMIN, client_strategy=ASYNC)


def code(n):
    return bad.get_response(n, timeout=5)[1]["result"]


check("only one filter is allowed", code(watch(bad, B, SUBTREE, ["cn"], "(cn=x)")) == 53)
many = [watch(bad, O, BASE, ["cn"]) for _ in range(6)]
check("one connection keeps five of these open", code(many[5]) == 11)
below = f"OU=Below,{O}"
admin.add(below, "organizationalUnit")
admin.add(f"CN=leaf,{below}", "contact")
deep = connect(ADMIN, client_strategy=ASYNC)
n = watch(deep, O, SUBTREE, ["isDeleted"])
admin.delete(below, controls=[("1.2.840.113556.1.4.805", True, None)])
x = news(deep, n, 2)
check("deleting a tree tells of everything in it", {y["dn"].split("\\0A")[0].split("\n")[0] for y in x} == {"OU=Below", "CN=leaf"}, x)
n = watch(deep, f"CN=Ann Lee,{U}", BASE, ["lastLogonTimestamp", "lockoutTime"])
admin.modify(B, {"lockoutThreshold": [(MODIFY_REPLACE, [2])]})
for _ in range(2):
    Connection(server, ANN[0], "wrong").bind()
x = news(deep, n, 1)
check("a locked account is news", len(x) == 1 and x[0]["raw_attributes"].get("lockoutTime", [b"0"]) != [b"0"], x)
admin.modify(B, {"lockoutThreshold": [(MODIFY_REPLACE, [0])]})
admin.modify(f"CN=Ann Lee,{U}", {"lockoutTime": [(MODIFY_REPLACE, [0])]})

low = connect(ANN, client_strategy=ASYNC)
n = watch(low, B, SUBTREE, ["cn", "isDeleted"])
admin.add(f"CN=secret,CN=Deleted Objects,{B}", "container")
hidden = admin.result["result"] == 0
change(f"CN=quiet,{O}", description=(MODIFY_REPLACE, ["x"]))
admin.delete(f"CN=quiet,{O}")
x = news(low, n, 2)
check("another user hears of changes too, and of a deletion they could see", any("DEL:" in y["dn"] for y in x) and len(x) == 2, x)
gone = x[-1]["dn"] if x else ""
admin.modify(gone, {"description": [(MODIFY_REPLACE, ["y"])]}, controls=[("1.2.840.113556.1.4.417", True, None)])
check("but not of what happens where they may not look", not hidden and not news(low, n, 1, 0.7))
got, _, _ = sync(before, who=ann, own=True, values=True)
s = got.get("CN=staff," + U, {})
check("and DirSync does not give them the names of deleted members", s and not any(b"DEL:" in y for y in s.get("member;range=0-0", [])), s)
for c in (listen, bad, deep, low, admin, ann):
    c.unbind()
sys.exit(fails)
