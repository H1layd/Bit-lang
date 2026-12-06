# TLS for conn: remaining stage

Status on 6 December 2026: **not implemented in sysops**. The first five system
primitives are implemented; the task explicitly permits a separate TLS stage with
a concrete design. No secure method or HTTPS guarantee is advertised as working.

## Existing foundation and the inspected prototype

The runtime already provides TCP sockets, binary send/receive, deadlines and
explicit close. Cryptographic OS entropy is now available. None of those by
itself validates certificates or makes a connection TLS.

A separate experimental implementation contains its own TLS 1.3, cryptographic
primitives and X.509 parser. In the inspected snapshot, the parser skips an
extension's critical flag and recognizes only SAN and BasicConstraints; it does
not reject unknown critical extensions. [RFC 5280](https://www.rfc-editor.org/rfc/rfc5280#section-4.2) requires rejection of critical
extensions that cannot be processed. This is a source-review finding; a full
certificate-adversary test suite has not been run on that prototype. It is not
ported as a verified TLS provider. Key usage, path length and name constraints
also need explicit coverage.

## API and implementation

Keep the agreed action syntax, with no new words or insecure mode:

```bit
do(c >> secure("example.org"));
do(c >> secure("localhost", "test-ca.pem"));
```

The host is the peer identity, not an instruction to reconnect. Use the existing
connected TCP socket. DNS identity verification and SNI must both be configured;
IP literals require IP SAN verification. The optional CA file supplies the trust
anchors for this connection; it must not modify the global trust store.

Use OpenSSL on Linux/macOS, loaded lazily at secure, and SChannel on Windows.
OpenSSL is not guaranteed to be installed on macOS: absence must be a recoverable
secure error, not an import/startup failure. Libraries can use the existing locked
loader cache, but provider function tables must have exact native signatures.
No curl, openssl executable, shell, or external utility runs in the application.

Maintain a locked registry keyed by the socket, with pending/active/failed/closed
state and owned provider context. Route **all** send, recv, recv_bytes, timed reads
and close through it, preserving embedded NULs on the bytes path. Handle partial
records, short writes, EOF, close_notify and provider WANT_READ/WANT_WRITE with
absolute monotonic deadlines. Specify per-connection operation synchronization;
never hold the process-wide registry lock across blocking I/O. Failed secure
must not allow an accidental plaintext send afterwards. Closing releases every
provider context/buffer and prevents stale registry entries on socket reuse.

Enable certificate-chain and host verification before the handshake. SChannel
custom-CA validation needs a connection-local trust engine and HTTPS/server-auth
policy; turning off its automatic validation requires complete explicit checks.
Validation covers dates, trust, constraints, purpose and critical extensions.
Define revocation behavior explicitly instead of silently ignoring provider
verification errors. Loader, transport, certificate, protocol and allocation
failures need stable recover errors with cleanup before unwinding.

## Acceptance and work size

Three implementation/test stages remain:

1. OpenSSL adapter plus conn routing and local-server fixtures.
2. SChannel handshake/record processing, custom trust and the same fixtures.
3. Cross-platform negative cases, lifecycle/thread tests and full regression.

A planning estimate is 5–10 focused engineering days including validation; refine
it after the Windows custom-CA vertical slice, which has the most uncertainty.

Use a local Python ssl server and test CA. Require successful text/binary exchange,
wrong CA, wrong host, expiry, missing intermediate, invalid usage/constraints,
unknown critical extension, unavailable provider, timeout, fragmented records,
abrupt EOF and orderly shutdown. Run at least 100 successful/failing connection
cycles without growing live contexts. Verify SNI independently. Then repeat full
suites and self-hosting on macOS, Arch and Windows before publication.

References: [OpenSSL peer identity verification](https://docs.openssl.org/3.0/man3/SSL_set1_host/),
[Schannel validation](https://learn.microsoft.com/en-us/windows/win32/secauthn/manually-validating-schannel-credentials),
[RFC 5280](https://www.rfc-editor.org/rfc/rfc5280).
