# Alias scenarios

Test tooling behind [docs/DEVICE_ALIAS.md](../../docs/DEVICE_ALIAS.md). **Nothing in `lib/`
imports it and it is not part of `flutter build web`.** It uses the console in real Chrome
against an **isolated** backend, on the laboratory of
[`tool/device_administration`](../device_administration/README.md) (`lab.js`), whose safety
rules apply: a loopback address, a disposable database without any `.env`, its own headless
Chrome, and no password or token printed.

```bash
node tool/device_alias/scenarios.js --admin <json file> \
  --web-root <web root> --socket-io <socket.io.min.js> \
  --out <dir> [--only A,B] [--widths 1440,360] [--theme light|dark]
```

Every scenario makes its own device and can run alone. With `--serve` running apart they can
run in parallel processes, under a minute in all.

| | Scenario |
|---|---|
| A | a technician: without alias, set, changed and removed by the tablet, on the board and the detail without reloading; found by it; nothing to edit it with, and the `403` of the backend |
| B | an administrator adds, edits and removes it; only the alias is sent, `null` to remove it |
| C | the tablet changes it with the form open: an untouched field follows, a written one stays |
| D | during an assistance: one change, four in a row, and one with the read of the session cut; same peer, frames arriving, `ACTIVE`; then the history |
| E | the answer to a save lost, applied and not applied, and a request that arrives late |
| F | 1440 to 360 px, and Tab from Nombre to Alias |

The lost answers are cut in the page, before or after the backend gets the request.

The search field is focused, not clicked: in the semantics tree it is one node with the header
of its section, so the middle of its rectangle may be a filter or a row.
