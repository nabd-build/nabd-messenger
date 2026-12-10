# Test relay

**Status: no test relay is running right now.**

The 0.1.0 test relay was hosted on a GitHub Actions runner behind a free
Cloudflare quick tunnel. That host is gone (the project moved to GitLab), so
the address that shipped with the 0.1.0 notes
(`https://suppose-craft-wealth-floppy.trycloudflare.com`) no longer answers.
The app's default relay is still a placeholder for the same reason: a public
relay that stays up needs a host that stays up.

Run your own relay instead ([docs/SELF_HOSTING.md](SELF_HOSTING.md)) and point
the app at it in Settings, Relay server. It is one Go binary and needs no
account:

```bash
cd server && go build -o nabd-relay ./cmd/nabd-relay && ./nabd-relay
```

If you want a temporary public address for a relay you run yourself, a free
Cloudflare quick tunnel works and needs no account:

```bash
cloudflared tunnel --url http://127.0.0.1:8080
```

That address changes every time it restarts, it is not private to you, and
anyone with the link can reach it. For anything you care about, keep the relay
on a machine you control.
