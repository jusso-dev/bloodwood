// A test client for Active Directory Web Services. It uses Microsoft's own WCF libraries, whose
// message framing, sign-in stream and binary XML are the ones that the Active Directory module for
// PowerShell relies on. It is a test tool only: nothing here ships.
//
//   adws HOST get REFERENCE [ATTRIBUTE...]             one object, or "rootdse"
//   adws HOST search BASE SCOPE FILTER PAGE [ATTRIBUTE...]
//   adws HOST put REFERENCE (add|replace|delete) ATTRIBUTE [VALUE...]
//   adws HOST create PARENT RDN ATTRIBUTE=VALUE...
//   adws HOST delete REFERENCE [tree]
//   adws HOST limits
//   adws HOST action (Account|Topology)Management/NAME [FIELD=VALUE...]   a list is "FIELD=a|b"
//   adws HOST send ENDPOINT ACTION < BODY.xml
// Attributes are LDAP names, or "ad:NAME" for the ones that only this protocol has. "NAME;0-9"
// asks for a range, "base64:TEXT" is a binary value, and "sort:NAME" and "sort:-NAME" sort a
// search. ADWS_CONTROLS holds "OID[=BASE64]" separated by spaces.
using System.Net.Security;
using System.Security.Principal;
using System.ServiceModel;
using System.ServiceModel.Channels;
using System.Xml;
using System.Xml.Linq;

XNamespace ad = "http://schemas.microsoft.com/2008/1/ActiveDirectory";
XNamespace data = "http://schemas.microsoft.com/2008/1/ActiveDirectory/Data";
XNamespace lq = "http://schemas.microsoft.com/2008/1/ActiveDirectory/Dialect/LdapQuery";
XNamespace da = "http://schemas.microsoft.com/2006/11/IdentityManagement/DirectoryAccess";
XNamespace en = "http://schemas.xmlsoap.org/ws/2004/09/enumeration";
XNamespace ca = "http://schemas.microsoft.com/2008/1/ActiveDirectory/CustomActions";
XNamespace arrays = "http://schemas.microsoft.com/2003/10/Serialization/Arrays";
XNamespace xsi = "http://www.w3.org/2001/XMLSchema-instance";
XNamespace xsd = "http://www.w3.org/2001/XMLSchema";
const string Transfer = "http://schemas.xmlsoap.org/ws/2004/09/transfer/";
const string XPath = "http://schemas.microsoft.com/2008/1/ActiveDirectory/Dialect/XPath-Level-1";

var host = args[0];
var level = Environment.GetEnvironmentVariable("ADWS_LEVEL") == "sign" ? ProtectionLevel.Sign : ProtectionLevel.EncryptAndSign;
var binding = new NetTcpBinding(SecurityMode.Transport) { MaxReceivedMessageSize = 64 << 20, SendTimeout = TimeSpan.FromSeconds(20), OpenTimeout = TimeSpan.FromSeconds(20) };
binding.ReaderQuotas = XmlDictionaryReaderQuotas.Max;
binding.Security.Transport.ClientCredentialType = TcpClientCredentialType.Windows;
binding.Security.Transport.ProtectionLevel = level;

object[] Prefixes() => [new XAttribute(XNamespace.Xmlns + "ad", ad), new XAttribute(XNamespace.Xmlns + "addata", data), new XAttribute(XNamespace.Xmlns + "xsi", xsi), new XAttribute(XNamespace.Xmlns + "xsd", xsd)];
string Reference(string s) => s == "rootdse" ? "11111111-1111-1111-1111-111111111111" : s;
XElement Attribute(XName element, string s)
{
    var part = s.Split(';');
    var e = new XElement(element, part[0].StartsWith("ad:") ? part[0] : "addata:" + part[0]);
    if (part.Length > 1) { var r = part[1].Split('-'); e.Add(new XAttribute("RangeLow", r[0]), new XAttribute("RangeHigh", r[1])); }
    return e;
}
XElement Value(string s) => s.StartsWith("base64:")
    ? new XElement(ad + "value", new XAttribute(xsi + "type", "xsd:base64Binary"), s[7..])
    : new XElement(ad + "value", new XAttribute(xsi + "type", "xsd:string"), s);
XElement? Controls()
{
    var list = Environment.GetEnvironmentVariable("ADWS_CONTROLS");
    return string.IsNullOrEmpty(list) ? null : new XElement(ad + "controls", list.Split(' ').Select(c =>
    {
        var p = c.Split('=', 2);
        var e = new XElement(ad + "control", new XAttribute("type", p[0]), new XAttribute("criticality", "true"));
        if (p.Length > 1) e.Add(new XElement(ad + "controlValue", new XAttribute(xsi + "type", "xsd:base64Binary"), p[1]));
        return e;
    }));
}

var channels = new Dictionary<string, IService>();
XElement? Call(string endpoint, string action, XElement? body, string? reference = null, bool extended = true)
{
    if (!channels.TryGetValue(endpoint, out var channel))
    {
        var to = new EndpointAddress(new Uri($"net.tcp://{host}:9389/ActiveDirectoryWebServices/Windows/{endpoint}"), new SpnEndpointIdentity("host/" + host));
        var factory = new ChannelFactory<IService>(binding, to);
        factory.Credentials.Windows.AllowedImpersonationLevel = TokenImpersonationLevel.Impersonation;
        channels[endpoint] = channel = factory.CreateChannel();
    }
    var m = body == null ? Message.CreateMessage(binding.MessageVersion, action) : Message.CreateMessage(binding.MessageVersion, action, body.CreateReader());
    var port = Environment.GetEnvironmentVariable("ADWS_INSTANCE") ?? "ldap:389";
    // The custom actions have a header of their own for the same thing.
    if (endpoint.EndsWith("Management")) m.Headers.Add(MessageHeader.CreateHeader("Server", ca.NamespaceName, port, true));
    else m.Headers.Add(MessageHeader.CreateHeader("instance", ad.NamespaceName, port));
    if (reference != null) m.Headers.Add(MessageHeader.CreateHeader("objectReferenceProperty", ad.NamespaceName, Reference(reference)));
    if (extended) m.Headers.Add(new Empty("IdentityManagementOperation", da.NamespaceName));
    var r = channel.Process(m);
    if (r.IsFault)
    {
        var f = MessageFault.CreateFault(r, 1 << 20);
        var detail = f.HasDetail ? ((XElement)XNode.ReadFrom(f.GetReaderAtDetailContents())).ToString() : "";
        Console.WriteLine($"fault {f.Code.SubCode?.Name}: {f.Reason}\n{detail}");
        Environment.Exit(3);
    }
    return r.IsEmpty ? null : (XElement)XNode.ReadFrom(r.GetReaderAtBodyContents());
}
void Show(XElement? e) { if (e != null) Console.WriteLine(e); }

try
{
    switch (args[1])
    {
        case "get":
            Show(Call("Resource", Transfer + "Get", new XElement(da + "BaseObjectSearchRequest", Prefixes(), new XAttribute("Dialect", XPath), args[3..].Select(a => Attribute(da + "AttributeType", a)), Controls()), args[2]));
            break;
        case "plain":
            Show(Call("Resource", Transfer + "Get", null, args[2], false));
            break;
        case "search":
        {
            var names = args[6..].Where(a => !a.StartsWith("sort:")).ToArray();
            var sort = args[6..].FirstOrDefault(a => a.StartsWith("sort:"))?[5..];
            var q = new XElement(en + "Enumerate", Prefixes(),
                new XElement(en + "Filter", new XAttribute("Dialect", lq.NamespaceName), new XElement(lq + "LdapQuery", new XElement(lq + "Filter", args[4]), new XElement(lq + "BaseObject", args[2]), new XElement(lq + "Scope", args[3]))));
            if (names.Length > 0) q.Add(new XElement(ad + "Selection", new XAttribute("Dialect", XPath), names.Select(a => Attribute(ad + "SelectionProperty", a))));
            if (sort != null) q.Add(new XElement(ad + "Sorting", new XAttribute("Dialect", XPath), new XElement(ad + "SortingProperty", new XAttribute("Ascending", !sort.StartsWith('-')), "addata:" + sort.TrimStart('-'))));
            var context = Call("Enumeration", en.NamespaceName + "/Enumerate", q, null, false)!.Element(en + "EnumerationContext")!.Value;
            for (var page = 1; ; page++)
            {
                var r = Call("Enumeration", en.NamespaceName + "/Pull", new XElement(en + "Pull", Prefixes(), new XElement(en + "EnumerationContext", context), new XElement(en + "MaxTime", "PT10S"), new XElement(en + "MaxElements", args[5]), Controls()), null, false)!;
                Console.WriteLine($"<!-- page {page}: {r.Element(en + "Items")!.Elements().Count()} -->");
                Show(r.Element(en + "Items"));
                if (r.Element(en + "EndOfSequence") != null) break;
            }
            break;
        }
        case "put":
            Show(Call("Resource", Transfer + "Put", new XElement(da + "ModifyRequest", Prefixes(), new XAttribute("Dialect", XPath),
                new XElement(da + "Change", new XAttribute("Operation", args[3]), Attribute(da + "AttributeType", args[4]), args.Length > 5 ? new XElement(da + "AttributeValue", args[5..].Select(Value)) : null), Controls()), args[2]));
            Console.WriteLine("changed");
            break;
        case "create":
            Show(Call("ResourceFactory", Transfer + "Create", new XElement(da + "AddRequest", Prefixes(), new XAttribute("Dialect", XPath),
                args[4..].Append("ad:relativeDistinguishedName=" + args[3]).Append("ad:container-hierarchy-parent=" + args[2]).Select(a => a.Split('=', 2)).GroupBy(p => p[0], p => p[1]).Select(g =>
                    new XElement(da + "AttributeTypeAndValue", Attribute(da + "AttributeType", g.Key), new XElement(da + "AttributeValue", g.Select(Value)))), Controls())));
            break;
        case "delete":
            if (args.Length > 3) Environment.SetEnvironmentVariable("ADWS_CONTROLS", "1.2.840.113556.1.4.805");
            // Controls go straight into the body of a delete.
            Call("Resource", Transfer + "Delete", Controls() is { } c ? new XElement(c.Name, Prefixes(), c.Elements()) : null, args[2], false);
            Console.WriteLine("deleted");
            break;
        case "limits":
        {
            var start = new XElement(en + "Enumerate", new XElement(en + "Expires", "PT1M"));
            var ids = Enumerable.Range(0, 5).Select(_ => Call("Enumeration", en.NamespaceName + "/Enumerate", start, null, false)!.Element(en + "EnumerationContext")!).ToArray();
            Show(Call("Enumeration", en.NamespaceName + "/GetStatus", new XElement(en + "GetStatus", ids[0]), null, false));
            Show(Call("Enumeration", en.NamespaceName + "/Renew", new XElement(en + "Renew", ids[0], new XElement(en + "Expires", "PT10M")), null, false));
            Call("Enumeration", en.NamespaceName + "/Release", new XElement(en + "Release", ids[0]), null, false);
            Call("Enumeration", en.NamespaceName + "/Enumerate", start, null, false);
            Console.WriteLine("five at once");
            Call("Enumeration", en.NamespaceName + "/Enumerate", start, null, false);
            break;
        }
        case "action":
        {
            var name = args[2].Split('/');
            var fields = args[3..].Select(a => a.Split('=', 2)).Select(p => p[1].Contains('|') || p[0] is "Names" or "NtdsSettingsDN"
                ? new XElement(ca + p[0], p[1].Split('|').Select(x => new XElement(arrays + "string", x)))
                : new XElement(ca + p[0], p[1]));
            Show(Call(name[0], ca.NamespaceName + "/" + args[2], new XElement(ca + (name[1] + "Request"), fields), null, false));
            break;
        }
        case "send":
            Show(Call(args[2], args[3], XElement.Parse(Console.In.ReadToEnd()), null, false));
            break;
        default:
            throw new ArgumentException("unknown command " + args[1]);
    }
    foreach (var c in channels.Values) ((IClientChannel)c).Close();
}
catch (Exception e) when (e is CommunicationException or TimeoutException or System.Security.Authentication.AuthenticationException or System.ComponentModel.Win32Exception)
{
    for (Exception? x = e; x != null; x = x.InnerException) Console.WriteLine($"{x.GetType().Name}: {x.Message}");
    Environment.Exit(4);
}

[ServiceContract]
interface IService
{
    [OperationContract(Action = "*", ReplyAction = "*")]
    Message Process(Message m);
}

/// A header without content, which the receiver must understand.
class Empty(string name, string space) : MessageHeader
{
    public override string Name => name;
    public override string Namespace => space;
    public override bool MustUnderstand => true;
    protected override void OnWriteHeaderContents(XmlDictionaryWriter w, MessageVersion v) { }
}
