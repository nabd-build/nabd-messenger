# Test relay

**Status: not started yet.**

The "Test relay" workflow starts the relay on a free GitHub runner, exposes it
through a free Cloudflare quick tunnel, and rewrites this file with the current
address. Run it from Actions, Test relay, Run workflow.

Why it works this way: a real public relay that anyone can reach would normally
need a hosting account and often a card. This needs neither, because the runner
is already part of the repository's free CI minutes and the tunnel needs no
account. The trade-offs are real and are why this is a test relay only:

- it is public: anyone with the address can create an identity on it,
- it stops when the job ends (about five hours, the platform maximum is six),
- the address changes on every restart, so it has to be pasted again,
- it has no backup: the database is thrown away with the runner.

For anything you care about, run your own: `docs/SELF_HOSTING.md`.
