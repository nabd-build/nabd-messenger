# Security policy

Nabd is new cryptography-adjacent software. Treat reports seriously and it will
be treated the same way back.

## Reporting a vulnerability

Open a private report through GitHub's "Report a vulnerability" form on this
repository (Security tab). If that is unavailable, open an issue that says only
that you have a security report and how to reach you, with no details.

Please include:

- the version or commit,
- what an attacker gains,
- the steps to reproduce,
- any logs or captures with personal content removed.

## What to expect

- An acknowledgement within a few days.
- A fix or a written explanation of why it is not a bug.
- Credit in the release notes unless you ask otherwise.

## Scope

In scope: the app's cryptography, key storage, the relay's authentication and
authorization, and anything that leaks message content or metadata beyond what
`docs/THREAT_MODEL.md` already documents.

Out of scope: the documented limitations (metadata visibility to the relay,
device compromise, no post-quantum protection), and findings that need a rooted
device to reproduce without a corresponding threat.

## Please do not

- Test against someone else's relay.
- Send real personal data in a report.
- Open a public issue with exploit details.
