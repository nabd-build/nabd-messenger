# Contributing

Thanks for helping. Nabd is small enough that a good patch lands quickly.

## Ground rules

- Free and open-source dependencies only. No trackers, no analytics, no ads.
- No artificial limits in the app: rate limits, retention and size caps belong to
  the relay and are configurable.
- Never invent cryptography. Use an audited library or a published specification,
  and add a test vector for anything new.
- Original design and naming. No assets, icons or names from other messengers.
- Be honest in the docs. If it is not tested, say so.

## Workflow

1. Open an issue describing the change (the templates ask for the useful parts).
2. Branch from `main`, name it `feat/...`, `fix/...` or `docs/...`.
3. Commit in Conventional Commits (`feat(chat): ...`, `fix(relay): ...`).
4. Run the checks before pushing:

```bash
cd server && gofmt -l . && go vet ./... && go test ./...
cd app && flutter analyze && flutter test
```

5. Open a pull request against `main`. CI must be green.

## Code style

- Dart: `flutter analyze` clean, including infos. Prefer small widgets over
  helpers that build widgets.
- Go: `gofmt`, table-driven tests, no panics in request paths.
- Comments explain why, not what.

## Reporting bugs

Use the bug template and include the app version, Android version, what you
expected and what happened. Do not paste message contents; describe them.
