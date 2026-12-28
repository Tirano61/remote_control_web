# Application inventory scenarios

Test tooling behind [docs/DEVICE_APPLICATIONS.md](../../docs/DEVICE_APPLICATIONS.md).
**Nothing in `lib/` imports it and it is not part of `flutter build web`.** It uses the
console in real Chrome against an **isolated** backend, on the laboratory of
[`tool/device_administration`](../device_administration/README.md) (`lab.js`), whose safety
rules apply: a loopback address, a disposable database without any `.env`, its own headless
Chrome, and no password or token printed.

```bash
node tool/device_applications/scenarios.js --admin <json file> \
  --web-root <web root> --socket-io <socket.io.min.js> \
  --catalog <backend>/src/devices/applications/application-catalog.ts \
  --out <dir> [--only A,B] [--widths 1440,360] [--theme light|dark]
```

The catalog of applications is private to the backend: the scenarios read it from its code
when they run, and it must not be copied here.

Every scenario makes its own device and can run alone. With `--serve` running apart (it
needs neither `--admin` nor `--catalog`) they can run in parallel processes, under a
minute in all.

| | Scenario |
|---|---|
| A | never reported, the three groups, none installed, everything installed; a technician and an administrator; no package id on screen |
| B | the tablet disconnects: the notice, over the same data, without reading again |
| C | a failed first read, a failed refresh (lost, `503`, `403`) that keeps the data and their date, `401`; and the real `401` and `404` of the backend |
| D | the dialog of a request `WAITING`, `ASSIGNED` and `ACCEPTED`, which stays as it was; Escape |
| E | during an assistance: open, refresh, four errors, its detail and back, with the same peer and frames arriving |
| F | 1440 to 360 px, and Tab |

The failed answers of C and E are made in the page: a real backend does not give them on
demand.
