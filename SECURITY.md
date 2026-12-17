# Security policy

[Русский](SECURITY.ru.md)

## Scope

Report security issues in the Bit compiler, generated runtime, official compiler
plugins, or the official release installer and updater. Ordinary bugs, feature
requests, and issues in unrelated third-party packages are outside this policy.
Bit is an early preview; this is not a production support, response-time, or
backport commitment.

## Private reporting

Open the [repository's Security Advisories page](https://github.com/H1layd/Bit-lang/security/advisories).
If GitHub offers **Report a vulnerability** and identifies the form as a private
report to this repository's maintainers, use it. This policy does not assert that
the form is enabled. If it is not available, no alternate private channel is
listed here. Do not post vulnerability details in a public issue, pull request,
discussion, commit, or comment.

Provide the version and the build identity from `bitc --version --verbose`, the
OS and CPU, which component is affected, the impact you observed, and any
necessary context that is safe to share. Redact secrets, personal information and
third-party data; do not submit credentials or raw customer logs. Keep details
private while coordinating disclosure with the maintainer. Only test systems
and data you own or are authorized to test.
