"""Rules of the directory, checked with ldap3: accounts, groups, computed attributes, the root DSE,
filters, deletion and access control. samba-tool sets the permissions."""
import ssl, struct, subprocess, sys, uuid
from ldap3 import BASE, LEVEL, SUBTREE, MODIFY_ADD, MODIFY_DELETE, MODIFY_REPLACE, Connection, Server, Tls

B = "DC=corp,DC=example,DC=test"
U, O = "CN=Users," + B, "OU=Rules," + B
PW = sys.argv[1]
server = Server("ldaps://127.0.0.1", get_info=None, tls=Tls(validate=ssl.CERT_NONE))
fails = 0
BIN = ("1.2.840.113556.1.4.417", True, None)


def check(name, ok, detail=""):
    global fails
    print(("ok    " if ok else "FAIL  ") + name + ("" if ok else f"\n      {str(detail)[:900]}"), flush=True)
    fails += not ok


def connect(name, password):
    return Connection(server, f"{name}@corp.example.test", password, auto_bind=True, check_names=False)


a = connect("administrator", PW)


def add(dn, classes, who=a, **attrs):
    who.add(dn, classes, {k.replace("_", "-"): v for k, v in attrs.items()})
    return who.result["result"]


def put(dn, who=a, op=MODIFY_REPLACE, controls=None, **attrs):
    who.modify(dn, {k.replace("_", "-"): [(op, v if isinstance(v, list) else [v])] for k, v in attrs.items()}, controls=controls)
    return who.result["result"]


def get(dn, *attrs, who=a, what="(objectClass=*)", scope=BASE, controls=None):
    """Raw values of one object: a list for several names, or the values of the only one."""
    who.search(dn, what, scope, attributes=list(attrs), controls=controls)
    e = [x for x in who.response or [] if x["type"] == "searchResEntry"]
    if not e:
        return None
    r = {k.lower(): v for k, v in e[0]["raw_attributes"].items()}
    out = [[x.decode("utf-8", "replace") if isinstance(x, bytes) else x for x in (r.get(n.lower()) or [])] for n in attrs]
    return out[0] if len(attrs) == 1 else out


def one(dn, attr, **more):
    v = get(dn, attr, **more)
    return v[0] if v else None


def find(what, base=B, who=a, scope=SUBTREE, attrs=("cn",), controls=None):
    who.search(base, what, scope, attributes=list(attrs), controls=controls)
    return sorted(x["dn"] for x in who.response or [] if x["type"] == "searchResEntry")


def utf16(p):
    return f'"{p}"'.encode("utf-16-le")


def user(name, password="Granite-Peak-Rock-61", parent=O, **attrs):
    dn = f"CN={name},{parent}"
    r = add(dn, "user", sAMAccountName=name, unicodePwd=utf16(password), userAccountControl="512", **attrs)
    assert r == 0, a.result
    return dn


def allow(dn, sddl):
    r = subprocess.run(["samba-tool", "dsacl", "set", "--objectdn=" + dn, "--sddl=" + sddl, "-H", "ldap://dc1.corp.example.test", "--use-kerberos=required"], capture_output=True, text=True)
    assert r.returncode == 0, r.stderr[-600:]


def signs_in(name, password):
    return Connection(server, f"{name}@corp.example.test", password).bind()


subprocess.run(["kinit", "administrator"], input=PW + "\n", text=True, check=True, stdout=subprocess.DEVNULL)
assert add(O, "organizationalUnit") == 0


def a_fault(name, password):
    c = Connection(server, f"{name}@corp.example.test", password)
    c.bind()
    return c.result["message"]



# Accounts
check("a new user starts switched off, without a password", add(f"CN=plain,{O}", "user", sAMAccountName="plain") == 0 and get(f"CN=plain,{O}", "userAccountControl", "sAMAccountType", "primaryGroupID", "pwdLastSet", "accountExpires", "badPwdCount") == [["546"], ["805306368"], ["513"], ["0"], ["9223372036854775807"], ["0"]], get(f"CN=plain,{O}", "userAccountControl", "sAMAccountType", "primaryGroupID", "pwdLastSet", "accountExpires"))
check("a new computer has its own kind and group", add(f"CN=pc,{O}", "computer", sAMAccountName="pc$", userAccountControl="4128") == 0 and get(f"CN=pc,{O}", "sAMAccountType", "primaryGroupID") == [["805306369"], ["515"]], get(f"CN=pc,{O}", "sAMAccountType", "primaryGroupID"))
odd = [n for n in ("a[b", "a:b", "a|b", "a+b", "a*b", "a?b", "a<b", 'a"b', "a/b", "end.", " ") if add(f"CN=odd,{O}", "user", sAMAccountName=n) == 0]
check("account names with special characters are refused", not odd, odd)
check("an account has one kind", put(f"CN=plain,{O}", userAccountControl="4640") != 0)
check("a new kind of account brings its own primary group", put(f"CN=pc,{O}", userAccountControl="514") == 0 and one(f"CN=pc,{O}", "primaryGroupID") == "513" and put(f"CN=pc,{O}", userAccountControl="4130") == 0 and one(f"CN=pc,{O}", "primaryGroupID") == "515", a.result)
smart = user("smart")
check("asking for a smart card makes the password unknown", put(smart, userAccountControl="262656") == 0 and not signs_in("smart", "Granite-Peak-Rock-61") and put(smart, userAccountControl="512") == 0 and not signs_in("smart", "Granite-Peak-Rock-61"))
check("a new account can need a card from the start", add(f"CN=card,{O}", "user", sAMAccountName="card", userAccountControl="262656") == 0 and one(f"CN=card,{O}", "userAccountControl") == "262656", a.result)
check("and can have to choose a new password at once", add(f"CN=fresh,{O}", "user", sAMAccountName="fresh", unicodePwd=utf16("Granite-Peak-Rock-61"), userAccountControl="512", pwdLastSet="0") == 0 and one(f"CN=fresh,{O}", "pwdLastSet") == "0" and not signs_in("fresh", "Granite-Peak-Rock-61") and "773" in a_fault("fresh", "Granite-Peak-Rock-61"), a.result)
put(f"CN=fresh,{O}", pwdLastSet="-1")
a.modify(f"CN=fresh,{O}", {"pwdLastSet": [(MODIFY_REPLACE, ["0"])], "unicodePwd": [(MODIFY_REPLACE, [utf16("Granite-Peak-Rock-63")])]})
check("also when the order comes before the new password", a.result["result"] == 0 and one(f"CN=fresh,{O}", "pwdLastSet") == "0" and "773" in a_fault("fresh", "Granite-Peak-Rock-63"), a.result)
one_, two = user("one", userPrincipalName="shared@corp.example.test", servicePrincipalName=["web/shared"]), user("two")
check("a principal name belongs to one account", put(two, userPrincipalName="shared@corp.example.test") != 0 and "21C8" in a.result["message"].upper(), a.result)
check("so does a service name", put(two, servicePrincipalName="web/shared") != 0 and "21C7" in a.result["message"].upper(), a.result)
check("and an account name", put(two, sAMAccountName="one") != 0)

# Groups. Types: 2 global, 4 domain local, 8 universal, and the top bit for security.
S = -2147483648
kinds = {"g": 2, "l": 4, "u": 8}
for k, n in kinds.items():
    for i in "12":
        assert add(f"CN={k}{i},{O}", "group", sAMAccountName=k + i, groupType=str(S + n)) == 0, a.result
check("each kind of group has its account type", all(add(f"CN=t{i},{O}", "group", sAMAccountName=f"t{i}", groupType=str(t)) == 0 and one(f"CN=t{i},{O}", "sAMAccountType") == str(want) for i, (t, want) in enumerate([(S + 2, 0x10000000), (2, 0x10000001), (S + 4, 0x20000000), (4, 0x20000001), (S + 8, 0x10000000), (8, 0x10000001)])))
check("a group without a type is a global security group", add(f"CN=dflt,{O}", "group", sAMAccountName="dflt") == 0 and one(f"CN=dflt,{O}", "groupType") == str(S + 2))
check("a client cannot make a built-in group", add(f"CN=bi,{O}", "group", sAMAccountName="bi", groupType=str(S + 5)) != 0)
fits = {("g1", "g2"): True, ("g1", "u1"): False, ("g1", "l1"): False, ("u1", "g1"): True, ("u1", "u2"): True, ("u1", "l1"): False, ("l1", "g1"): True, ("l1", "u1"): True, ("l1", "l2"): True}
seen = {k: put(f"CN={k[0]},{O}", op=MODIFY_ADD, member=f"CN={k[1]},{O}") == 0 for k in fits}
check("groups hold the kinds of group that their scope allows", seen == fits, {k: v for k, v in seen.items() if fits[k] != v})
check("a global group does not become domain local in one step", put(f"CN=t0,{O}", groupType=str(S + 4)) != 0 and put(f"CN=t0,{O}", groupType=str(S + 8)) == 0 and put(f"CN=t0,{O}", groupType=str(S + 4)) == 0)
check("a global group inside another cannot become universal", put(f"CN=g2,{O}", groupType=str(S + 8)) != 0, a.result)
check("a universal group that holds one cannot become global", put(f"CN=u1,{O}", groupType=str(S + 2)) != 0, a.result)
token = one(f"CN=g1,{O}", "primaryGroupToken")
check("a primary group is one that the account is in", put(one_, primaryGroupID=token) != 0 and put(f"CN=g1,{O}", op=MODIFY_ADD, member=one_) == 0 and put(one_, primaryGroupID=token) == 0 and one(one_, "primaryGroupID") == token, a.result)
check("which then does not list it, and the old one does", one_ not in (get(f"CN=g1,{O}", "member") or []) and one_ in (get("CN=Domain Users," + U, "member") or []) and f"CN=g1,{O}" not in (get(one_, "memberOf") or []), (get(f"CN=g1,{O}", "member"), get("CN=Domain Users," + U, "member"), get(one_, "memberOf")))
check("nobody leaves their primary group", put("CN=Domain Users," + U, op=MODIFY_DELETE, member=two) != 0)

# Computed attributes
v = get(two, "canonicalName", "structuralObjectClass", "msDS-PrincipalName", "createTimeStamp", "modifyTimeStamp", "subSchemaSubEntry", "sDRightsEffective")
check("names and times are worked out", v[0] == ["corp.example.test/Rules/two"] and v[1][-1:] == ["user"] and v[2] == ["CORP\\two"] and v[3] and v[4] and v[5] == [f"CN=Aggregate,CN=Schema,CN=Configuration,{B}"] and v[6] == ["15"], v)
a.search(two, "(objectClass=*)", BASE, attributes=["parentGUID"])
mine = a.response[0]["raw_attributes"]["parentGUID"]
a.search(O, "(objectClass=*)", BASE, attributes=["objectGUID"])
check("a child knows its parent's GUID", mine == a.response[0]["raw_attributes"]["objectGUID"])
t = connect("two", "Granite-Peak-Rock-61")
wide, narrow = get(two, "allowedAttributes", "allowedAttributesEffective"), get(two, "allowedAttributes", "allowedAttributesEffective", who=t)
check("the attributes that someone may write are listed", len(wide[0]) > 200 and len(wide[1]) > len(narrow[1]) and "description" in wide[1] and "description" not in narrow[1], (len(wide[0]), len(wide[1]), len(narrow[1])))
kids = get(O, "allowedChildClasses", "allowedChildClassesEffective"), get(O, "allowedChildClassesEffective", who=t)
check("and the kinds of object that they may create", "user" in kids[0][0] and "user" in kids[0][1] and not kids[1], (len(kids[0][0]), kids[1]))
check("a container counts what is in it", int(one(O, "msDS-Approx-Immed-Subordinates") or 0) == len(find("(objectClass=*)", O, scope=LEVEL)))
check("a class knows where its objects may go", "organizationalUnit" in (get(f"CN=Organizational-Unit,CN=Schema,CN=Configuration,{B}", "possibleInferiors") or []) and "user" in get(f"CN=Organizational-Unit,CN=Schema,CN=Configuration,{B}", "possibleInferiors"))
sid = lambda b: "S-%d-%d" % (b[0], int.from_bytes(b[2:8], "big")) + "".join("-%d" % x for x in struct.unpack("<%dI" % b[1], b[8:]))


def sids(dn, attr, who=a):
    who.search(dn, "(objectClass=*)", BASE, attributes=[attr])
    return {sid(x) for x in who.response[0]["raw_attributes"].get(attr) or []}


put(f"CN=l1,{O}", op=MODIFY_ADD, member=two)
put(f"CN=u2,{O}", op=MODIFY_ADD, member=two)
of = {n: next(iter(sids(f"CN={n},{O}", "objectSid"))) for n in ("l1", "u1", "u2", "g1")}
every, wide_only = sids(two, "tokenGroups"), sids(two, "tokenGroupsGlobalAndUniversal")
check("a user's groups are followed all the way", {of["l1"], of["u1"], of["u2"]} <= every and of["g1"] not in every, every)
check("and without the domain local ones", {of["u1"], of["u2"]} <= wide_only and of["l1"] not in wide_only, wide_only)
check("a password's end is worked out", int(one(two, "msDS-UserPasswordExpiryTimeComputed")) > int(one(two, "pwdLastSet")) and put(two, userAccountControl="66048") == 0 and one(two, "msDS-UserPasswordExpiryTimeComputed") == "9223372036854775807" and put(two, userAccountControl="512") == 0)

# The root DSE
r = {k.lower(): [x.decode("utf-8", "replace") for x in v] for k, v in (a.search("", "(objectClass=*)", BASE, attributes=["*", "+"]) and a.response[0]["raw_attributes"]).items()}
C = "CN=Configuration," + B
want = {"defaultnamingcontext": B, "rootdomainnamingcontext": B, "configurationnamingcontext": C, "schemanamingcontext": "CN=Schema," + C, "subschemasubentry": "CN=Aggregate,CN=Schema," + C, "dnshostname": "dc1.corp.example.test",
        "servername": f"CN=DC1,CN=Servers,CN=Default-First-Site-Name,CN=Sites,{C}", "dsservicename": f"CN=NTDS Settings,CN=DC1,CN=Servers,CN=Default-First-Site-Name,CN=Sites,{C}", "ldapservicename": "corp.example.test:dc1$@CORP.EXAMPLE.TEST",
        "domainfunctionality": "7", "forestfunctionality": "7", "domaincontrollerfunctionality": "7", "issynchronized": "TRUE", "isglobalcatalogready": "TRUE"}
check("the root DSE says where everything is", all(r.get(k) == [v] for k, v in want.items()), {k: r.get(k) for k, v in want.items() if r.get(k) != [v]})
check("and what the server can do", {B, C, "CN=Schema," + C} <= set(r["namingcontexts"]) and {"3"} == set(r["supportedldapversion"]) and "1.2.840.113556.1.4.800" in r["supportedcapabilities"] and "1.2.840.113556.1.4.841" in r["supportedcontrol"] and "1.3.6.1.4.1.1466.20037" in r["supportedextension"] and "MaxPageSize" in r["supportedldappolicies"] and int(r["highestcommittedusn"][0]) > 0 and r["currenttime"][0].endswith("Z"), r)
t = connect("two", "Granite-Peak-Rock-61")
t.search("", "(objectClass=*)", BASE, attributes=["tokenGroups", "msDS-PrincipalName"])
me = t.response[0]["raw_attributes"]
check("it tells a client who it is", me["msDS-PrincipalName"] == [b"CORP\\two"] and of["l1"] in {sid(x) for x in me["tokenGroups"]}, me)

# Filters and names
put(two, description="Blue Gum")
G = str(uuid.UUID(bytes_le=(a.search(two, "(objectClass=*)", BASE, attributes=["objectGUID", "objectSid"]) and a.response[0]["raw_attributes"])["objectGUID"][0]))
SID = sid(a.response[0]["raw_attributes"]["objectSid"][0])
check("an approximate match is an equal one", find("(description~=blue gum)") == [two])
check("a rule finds any of several bits", two in find("(userAccountControl:1.2.840.113556.1.4.804:=514)", O) and f"CN=pc,{O}" in find("(userAccountControl:1.2.840.113556.1.4.804:=4098)", O) and two not in find("(userAccountControl:1.2.840.113556.1.4.804:=2)", O))
check("a rule may stand without an attribute only as an error or a miss", not find("(:1.2.840.113556.1.4.804:=2)", O))
check("filters take a SID as text", find(f"(objectSid={SID})") == [two])
check("an object is found by its GUID or SID as a name", one(f"<GUID={G}>", "cn") == "two" and one(f"<SID={SID}>", "cn") == "two" and one(f"<GUID={uuid.UUID(G).bytes_le.hex()}>", "cn") == "two")
check("an equals sign makes a name search exact", find("(anr==two)", O) == [two] and len(find("(anr=t)", O)) > 1 and not find("(anr==tw)", O), (find("(anr==two)", O), find("(anr==tw)", O)))
check("names of attributes do not depend on case", find("(OBJECTCLASS=*)", O) == find("(objectClass=*)", O))
check("a filter on an unknown attribute finds nothing, even turned round", not find("(noSuchThing=1)", O) and not find("(!(noSuchThing=1))", O), find("(!(noSuchThing=1))", O)[:3])
check("links are followed by a rule", find(f"(memberOf:1.2.840.113556.1.4.1941:=CN=l1,{O})", O) and two in find(f"(memberOf:1.2.840.113556.1.4.1941:=CN=u1,{O})", O))
check("a name with an impossible length in it is only a miss", find("(wellKnownObjects=B:18446744073709551615:00:DC=x)") == [] and find("(cn=two)") == [two], a.result)
long = struct.pack("<BBHIIII", 1, 0, 0x8004, 0, 0, 0, 20)
ace = lambda n: struct.pack("<BBHI", 0, 0, 36, 0x10) + struct.pack(">BBHI", 1, 5, 0, 5) + struct.pack("<5I", 21, 7, 7, 7, n)
for n, fine in ((1700, False), (1600, True)):
    acl = b"".join(ace(i) for i in range(n))
    r = put(f"CN=card,{O}", nTSecurityDescriptor=long + struct.pack("<BBHHH", 2, 0, 8 + len(acl), n, 0) + acl)
    check(f"a permission list of {n} entries is {'taken' if fine else 'too long'}", (r == 0) == fine and find("(cn=two)") == [two], a.result)
a.search(two, "(objectClass=*)", BASE, attributes=["objectGUID;binary"])
check("the binary option is accepted", any(k.lower().startswith("objectguid") and v for k, v in a.response[0]["raw_attributes"].items()), a.response[0]["raw_attributes"])
check("a compare gives true, false or an error", a.compare(two, "description", "Blue Gum") and not a.compare(two, "description", "Red Gum") and a.result["result"] == 5 and not a.compare(two, "info", "x") and a.result["result"] == 16, a.result)
a.modify_dn(two, "CN=two2", delete_old_dn=False)
check("a rename always drops the old name", a.result["result"] == 53, a.result)

# Deletion
gone = user("gone", description="keep me")
keep = one(gone, "objectSid") and None
a.delete(gone)
trash = find("(&(sAMAccountName=gone)(isDeleted=TRUE))", controls=[BIN])
v = get(trash[0], "lastKnownParent", "msDS-LastKnownRDN", "isRecycled", "description", controls=[BIN]) if trash else None
check("a deleted object says where it was, and has lost the rest", trash and v[0] == [O] and v[1] == ["gone"] and v[3] == [], v)
back = {"isDeleted": [(MODIFY_DELETE, [])], "distinguishedName": [(MODIFY_REPLACE, [gone])]}
t.modify(trash[0], back, controls=[BIN])
allow(O, f"(A;CI;CCDCLCRPWP;;;{SID})")
t = connect("two", "Granite-Peak-Rock-61")
t.modify(trash[0], back, controls=[BIN])
check("an ordinary user cannot bring it back, even to a place where they may create it", t.result["result"] == 50 and add(f"CN=may,{O}", "contact", who=t) == 0, t.result)
subprocess.run(["samba-tool", "dsacl", "delete", "--objectdn=" + O, f"--sddl=(A;CI;CCDCLCRPWP;;;{SID})", "-H", "ldap://dc1.corp.example.test", "--use-kerberos=required"], capture_output=True)
a.modify(trash[0], {**back, "description": [(MODIFY_REPLACE, ["back"])]}, controls=[BIN])
check("an administrator can, as the same object, and change it on the way", a.result["result"] == 0 and one(gone, "description") == "back" and one(gone, "sAMAccountName") == "gone" and not find("(&(sAMAccountName=gone)(isDeleted=TRUE))", controls=[BIN]), a.result)
P = f"CN=Partitions,{C}"
a.modify("", {"enableOptionalFeature": [(MODIFY_ADD, [f"{P}:766ddcd8-acd0-445e-f3b9-a7f9b6744f2a"])]})
check("the recycle bin goes on", a.result["result"] == 0 and "CN=Recycle Bin Feature" in (one(P, "msDS-EnabledFeature") or ""), a.result)
full = user("full", description="keep me")
boss, next_ = user("boss"), user("next")
put(one_, manager=boss)
put(full, manager=boss)
a.delete(boss)
put(one_, manager=next_)
old = find("(&(sAMAccountName=boss)(isDeleted=TRUE))", controls=[BIN])
a.modify(old[0], {"isDeleted": [(MODIFY_DELETE, [])], "distinguishedName": [(MODIFY_REPLACE, [boss])]}, controls=[BIN])
check("a restored manager is back, except where somebody took over", get(full, "manager") == [boss] and get(one_, "manager") == [next_], (get(full, "manager"), get(one_, "manager")))
put(f"CN=l2,{O}", op=MODIFY_ADD, member=full)
a.delete(full)
trash = find("(&(sAMAccountName=full)(isDeleted=TRUE))", controls=[BIN])
check("from then on a deleted object keeps its attributes", trash and one(trash[0], "description", controls=[BIN]) == "keep me", trash)
a.modify(trash[0], {"isDeleted": [(MODIFY_DELETE, [])], "distinguishedName": [(MODIFY_REPLACE, [full])]}, controls=[BIN])
grp = f"CN=team,{O}"
add(grp, "group", sAMAccountName="team")
put(grp, op=MODIFY_ADD, member=full)
a.delete(grp)
unseen = get(full, "memberOf") or []
lost = find("(&(sAMAccountName=team)(isDeleted=TRUE))", controls=[BIN])
a.modify(lost[0], {"isDeleted": [(MODIFY_DELETE, [])], "distinguishedName": [(MODIFY_REPLACE, [grp])]}, controls=[BIN])
check("a deleted group is in nobody's list, and comes back with its members", not any("team" in x for x in unseen) and grp in (get(full, "memberOf") or []) and get(grp, "member") == [full], (unseen, get(grp, "member")))
check("a restored user has its groups and password again", a.result["result"] == 0 and one(full, "description") == "keep me" and full in (get(f"CN=l2,{O}", "member") or []) and signs_in("full", "Granite-Peak-Rock-61"), (a.result, get(f"CN=l2,{O}", "member")))

# Permissions
TWO = SID
allow(f"CN=plain,{O}", f"(OA;;WP;bf967950-0de6-11d0-a285-00aa003049e2;;{TWO})")
check("a right to one attribute is a right to no other", put(f"CN=plain,{O}", who=t, description="mine") == 0 and put(f"CN=plain,{O}", who=t, info="mine") == 50, t.result)
allow(f"CN=plain,{O}", f"(D;;WP;;;{TWO})")
check("a denial comes before a grant", put(f"CN=plain,{O}", who=t, description="again") == 50)
assert add(f"OU=Hidden,{O}", "organizationalUnit") == 0 and add(f"CN=inside,OU=Hidden,{O}", "contact") == 0
allow(f"OU=Hidden,{O}", f"(D;;LC;;;{TWO})")
check("what someone may not list is not there for them", not find("(cn=inside)", who=t) and find("(cn=inside)") and get(f"CN=inside,OU=Hidden,{O}", "cn", who=t) is None)
D = f"CN=Directory Service,CN=Windows NT,CN=Services,{C}"
allow(f"OU=Hidden,{O}", f"(A;;LO;;;{TWO})")
allow(f"CN=inside,OU=Hidden,{O}", f"(A;;LO;;;{TWO})")
check("unless list object mode is on and both may be listed one by one", put(D, dSHeuristics="001") == 0 and find("(cn=inside)", who=t) == [f"CN=inside,OU=Hidden,{O}"])
check("anonymous clients see only the root DSE", not Connection(server, auto_bind=True, check_names=False).search(B, "(objectClass=*)", BASE, attributes=["cn"]))
stranger = Connection(server, auto_bind=True, check_names=False)
stranger.compare(B, "objectClass", "domain")
check("nor can they compare", stranger.result["result"] == 1, stranger.result)
check("and the old switch for that changes nothing", put(D, dSHeuristics="0000002") == 0 and not bool(find("(objectClass=domain)", scope=BASE, who=Connection(server, auto_bind=True, check_names=False))))
put(D, dSHeuristics=[])
E1 = f"CN=Employee-ID,CN=Schema,{C}"
put(f"CN=full,{O}", employeeID="77")
before = one(f"CN=full,{O}", "employeeID", who=t)
put(E1, searchFlags="128")
a.modify("", {"schemaUpdateNow": [(MODIFY_ADD, ["1"])]})
check("an attribute marked confidential is hidden from readers", before == "77" and connect("two", "Granite-Peak-Rock-61") and one(f"CN=full,{O}", "employeeID", who=connect("two", "Granite-Peak-Rock-61")) is None and not find("(employeeID=77)", who=connect("two", "Granite-Peak-Rock-61")) and one(f"CN=full,{O}", "employeeID") == "77", before)
assert add(f"CN=join,{O}", "group", sAMAccountName="join", groupType=str(S + 2)) == 0
allow(f"CN=join,{O}", f"(OA;;SW;bf9679c0-0de6-11d0-a285-00aa003049e2;;PS)(OA;;SW;bf9679c0-0de6-11d0-a285-00aa003049e2;;{TWO})")
check("the right to join adds oneself and nobody else", put(f"CN=join,{O}", who=t, op=MODIFY_ADD, member=full) == 50 and put(f"CN=join,{O}", who=t, op=MODIFY_ADD, member=two) == 0, t.result)
allow(f"CN=plain,{O}", f"(A;;WO;;;{TWO})")
check("the right to delete children is one of two ways to delete", (t.delete(f"CN=g2,{O}") or t.result["result"]) == 50 and (allow(O, f"(A;;DC;;;{TWO})") or t.delete(f"CN=g2,{O}")), t.result)

# The password policy
low = user("low")
change = lambda old, new: connect("low", old).modify(low, {"unicodePwd": [(MODIFY_DELETE, [utf16(old)]), (MODIFY_ADD, [utf16(new)])]})
check("a password cannot be changed again at once", not change("Granite-Peak-Rock-61", "Granite-Peak-Rock-62"))
put(B, minPwdAge="0")
check("the rules hold for a change: length, variety and history", not change("Granite-Peak-Rock-61", "Ab1-") and not change("Granite-Peak-Rock-61", "granitepeakrock") and not change("Granite-Peak-Rock-61", "Granite-Peak-Rock-61") and change("Granite-Peak-Rock-61", "Granite-Peak-Rock-62"))
put(B, lockoutThreshold="3", lockoutDuration="-18000000000", lockOutObservationWindow="-18000000000")
for _ in range(2):
    signs_in("low", "wrong")
n = one(low, "badPwdCount")
signs_in("low", "Granite-Peak-Rock-62")
check("wrong passwords are counted, and a right one clears the count", n == "2" and one(low, "badPwdCount") == "0", (n, one(low, "badPwdCount")))
for _ in range(3):
    signs_in("low", "wrong")
check("too many lock the account", not signs_in("low", "Granite-Peak-Rock-62") and int(one(low, "msDS-User-Account-Control-Computed")) & 16 and put(low, lockoutTime="0") == 0 and signs_in("low", "Granite-Peak-Rock-62"), get(low, "msDS-User-Account-Control-Computed", "lockoutTime"))
for _ in range(2):
    signs_in("low", "wrong")
n = one(low, "badPwdCount")
check("an unlock starts the count again, also when the account was unlocked before", n == "2" and put(low, lockoutTime="0") == 0 and one(low, "badPwdCount") == "0", (n, one(low, "badPwdCount")))
sys.exit(min(fails, 99))
