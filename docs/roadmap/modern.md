# Modern additions

This file lists what Bloodwood adds beyond Active Directory, or takes from its newest releases ahead of
the rest. [direction.md](../direction.md) gives the order and the reasons.

## Signing in

| ID | Item | What it does | Source | Status | Notes |
|---|---|---|---|---|---|
| NEW-001 | SPAKE pre-authentication | Proves a password to the KDC without sending anything that can be used to guess it offline. | [RFC 9588](https://www.rfc-editor.org/rfc/rfc9588) | client-tested | MIT kinit, SSSD and adcli use it by themselves. edwards25519 only, and not inside FAST armor, where the sign-in is hidden already |
| NEW-002 | SPAKE second factor | Carries a second factor in the same exchange. | [RFC 9588](https://www.rfc-editor.org/rfc/rfc9588) | not started | Needs NEW-001 |
| NEW-003 | Encrypted timestamps can be refused | Stops clients from falling back to a form that can be guessed offline. | [RFC 9588](https://www.rfc-editor.org/rfc/rfc9588) | client-tested | MIT kinit and macOS kinit. `encrypted_timestamps = false` |
| NEW-004 | Certificate sign-in without weak forms | Uses P-256, SHA-2 and exact mappings only. | [RFC 5349](https://www.rfc-editor.org/rfc/rfc5349) | client-tested | MIT kinit. See [certificates.md](../certificates.md) |
| NEW-005 | Passkey registration | Lets a user add a passkey to an account. | [WebAuthn Level 3](https://www.w3.org/TR/webauthn-3/) | client-tested | Chromium and Firefox with simulated authenticators. See [the guide](../guide/passkeys.md) |
| NEW-006 | Passkey sign-in | Signs a user in with a passkey in the browser. | [WebAuthn Level 3](https://www.w3.org/TR/webauthn-3/) | client-tested | The same. For the account site, and for web applications through NEW-010 |
| NEW-007 | Passkey policy | Chooses which authenticators are accepted, by attestation and user verification. | [WebAuthn Level 3](https://www.w3.org/TR/webauthn-3/) | partial | The user is always verified, and shared passkeys can be refused (`synced_passkeys`). No attestation, so no list of allowed models |
| NEW-008 | Security keys for Kerberos | Turns a sign-in with a security key into a ticket. | [CTAP 2.2](https://fidoalliance.org/specs/fido-v2.2-ps-20250714/fido-client-to-authenticator-protocol-v2.2-ps-20250714.html) | not started | Needs a client part |
| NEW-009 | Kerberos over HTTPS | Relays Kerberos for clients outside the network. | [MS-KKDCP](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-kkdcp/5bcebb8d-b747-4ee5-9453-428aec1c5c38) | client-tested | MIT kinit, kvno and kpasswd. `kdc_proxy = true` |

## Web applications

| ID | Item | What it does | Source | Status | Notes |
|---|---|---|---|---|---|
| NEW-010 | OpenID Connect provider | Signs users in to web applications with their directory account. | [OpenID Connect Core 1.0](https://openid.net/specs/openid-connect-core-1_0.html) | client-tested | Apache `mod_auth_openidc`, and by hand [Grafana](../guide/app-grafana.md), [Gitea](../guide/app-gitea.md) and [Nextcloud](../guide/app-nextcloud.md). `openid = true`. See [the guide](../guide/web-applications.md) |
| NEW-011 | Provider metadata | Publishes endpoints and keys, so that applications configure themselves. | [RFC 8414](https://www.rfc-editor.org/rfc/rfc8414) | client-tested | The same. Also at the address of OpenID Connect Discovery |
| NEW-012 | Authorization code flow with PKCE | Protects the code from being stolen. | [RFC 7636](https://www.rfc-editor.org/rfc/rfc7636), [RFC 9700](https://www.rfc-editor.org/rfc/rfc9700) | client-tested | The same. Every application has to use it. An administrator can let one off that has a secret and does not know it, such as Gitea 29 |
| NEW-013 | Pushed authorization requests | Keeps request details out of the browser. | [RFC 9126](https://www.rfc-editor.org/rfc/rfc9126) | not started |  |
| NEW-014 | Tokens bound to a key (DPoP) | Makes a stolen token useless without its key. | [RFC 9449](https://www.rfc-editor.org/rfc/rfc9449) | not started |  |
| NEW-015 | Tokens bound to a client certificate | Does the same with mutual TLS. | [RFC 8705](https://www.rfc-editor.org/rfc/rfc8705) | not started |  |
| NEW-016 | JWT access tokens | Gives access tokens a standard form that services can check alone. | [RFC 9068](https://www.rfc-editor.org/rfc/rfc9068) | not started |  |
| NEW-017 | Device authorization | Signs in on devices without a browser. | [RFC 8628](https://www.rfc-editor.org/rfc/rfc8628) | not started |  |
| NEW-018 | Token exchange | Trades a Kerberos ticket or token for one with a narrower purpose. | [RFC 8693](https://www.rfc-editor.org/rfc/rfc8693) | not started |  |
| NEW-019 | Step-up sign-in | Asks for a stronger or fresher sign-in when an application needs it. | [RFC 9470](https://www.rfc-editor.org/rfc/rfc9470) | partial | `prompt=login` and `max_age` work, and `amr` says how somebody signed in. No `acr_values` |
| NEW-020 | Token introspection | Tells a service whether a token still counts. | [RFC 7662](https://www.rfc-editor.org/rfc/rfc7662) | not started |  |
| NEW-039 | Back-channel logout | Tells applications when somebody signs out, or when an account is switched off. | [OpenID Connect Back-Channel Logout 1.0](https://openid.net/specs/openid-connect-backchannel-1_0.html) | client-tested | Apache `mod_auth_openidc`. The server that people signed in at does it, or the one in charge of the shared address (NEW-041). See [the guide](../guide/web-applications.md#signing-out) |
| NEW-040 | Sign-out from an application | Lets an application sign a person out everywhere, and asks them when it is not clear who wants that. | [OpenID Connect RP-Initiated Logout 1.0](https://openid.net/specs/openid-connect-rpinitiated-1_0.html) | client-tested | The same |
| NEW-041 | One address for web applications | Lets another server take over the sign-in of web applications when the first one is lost, by an administrator's command. | [OpenID Connect Core 1.0](https://openid.net/specs/openid-connect-core-1_0.html), section 10.1.1 for the change of keys | client-tested | Apache `mod_auth_openidc`, and by hand Grafana, Gitea and Nextcloud. The keys of servers that could take over are published ahead of time. See [the guide](../guide/sign-in-address.md). |

## Other systems and workloads

| ID | Item | What it does | Source | Status | Notes |
|---|---|---|---|---|---|
| NEW-021 | SCIM schema | Shows users and groups in the form that cloud services read. | [RFC 7643](https://www.rfc-editor.org/rfc/rfc7643) | not started |  |
| NEW-022 | SCIM service | Lets other systems read and change accounts over HTTPS. | [RFC 7644](https://www.rfc-editor.org/rfc/rfc7644) | not started |  |
| NEW-023 | Shared signals | Tells other systems about security events. | [Shared Signals Framework 1.0](https://openid.net/specs/openid-sharedsignals-framework-1_0-final.html) | not started |  |
| NEW-024 | Session revoked events | Ends sessions elsewhere when an account is disabled or a password changes. | [CAEP 1.0](https://openid.net/specs/openid-caep-1_0-final.html) | not started | Needs NEW-023 |
| NEW-025 | Workload identities | Gives programs a short-lived identity instead of a stored password. | [SPIFFE](https://spiffe.io/docs/latest/spiffe-about/overview/) | not started |  |
| NEW-026 | Certificates over ACME | Issues and renews certificates for members without a person. | [RFC 8555](https://www.rfc-editor.org/rfc/rfc8555) | not started | Needs a certificate authority |

## Network and cryptography

| ID | Item | What it does | Source | Status | Notes |
|---|---|---|---|---|---|
| NEW-027 | Channel bindings for TLS 1.3 | Ties a sign-in to its TLS connection, so that it cannot be relayed. | [RFC 9266](https://www.rfc-editor.org/rfc/rfc9266) | not started | See LDP-069 |
| NEW-028 | TLS 1.3 only | Leaves out every older version. | [RFC 9846](https://www.rfc-editor.org/rfc/rfc9846) | client-tested | OpenLDAP and OpenSSL |
| NEW-029 | DNS over TLS | Encrypts questions to the domain's DNS server. | [RFC 7858](https://www.rfc-editor.org/rfc/rfc7858) | not started |  |
| NEW-030 | DNS over HTTPS | Does the same in the form that Windows clients use. | [RFC 8484](https://www.rfc-editor.org/rfc/rfc8484) | not started |  |
| NEW-031 | Hybrid post-quantum key exchange in TLS | Protects recorded traffic from future quantum computers. | [draft-ietf-tls-ecdhe-mlkem](https://datatracker.ietf.org/doc/draft-ietf-tls-ecdhe-mlkem/), [FIPS 203](https://csrc.nist.gov/pubs/fips/203/final) | not started | Depends on Blood's `tls` package |
| NEW-032 | Post-quantum certificates | Signs certificates with ML-DSA. | [RFC 9881](https://www.rfc-editor.org/rfc/rfc9881), [FIPS 204](https://csrc.nist.gov/pubs/fips/204/final) | not started |  |
| NEW-033 | Kerberos keys with SHA-2 | Offers the newer encryption types beside the usual ones. | [RFC 8009](https://www.rfc-editor.org/rfc/rfc8009) | client-tested | MIT Kerberos |

## Running it

| ID | Item | What it does | Source | Status | Notes |
|---|---|---|---|---|---|
| NEW-034 | Structured event log | Writes each event with fields that tools can read. | [RFC 5424](https://www.rfc-editor.org/rfc/rfc5424) | not started | Today's log is plain text |
| NEW-035 | Events and metrics over OpenTelemetry | Sends them to the monitoring that is already there. | [OTLP](https://opentelemetry.io/docs/specs/otlp/) | not started |  |
| NEW-036 | One program, no other services | Runs every role in one process without a database or web server beside it. | [Architecture](../../ARCHITECTURE.md) | working |  |
| NEW-037 | Parsers without permissions | Keeps code that reads network input away from files and sockets, checked by the compiler. | [Architecture](../../ARCHITECTURE.md) | working |  |
| NEW-038 | Changes with a condition | Makes a change only if a filter still matches the object, so that two administrators on one server cannot undo each other. | [RFC 4528](https://www.rfc-editor.org/rfc/rfc4528) | client-tested | OpenLDAP `ldapmodify`. Renames and deletions take it too, with unit tests only. The console uses it for permissions |
