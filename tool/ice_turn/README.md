# ICE/TURN lab (WEB Prompt 37)

Test tooling behind `docs/ICE_TURN_INTEGRATION.md`. **Nothing in `lib/` imports it
and it is not part of `flutter build web`.** It runs the technician console in real
Chrome against an **isolated** backend and a real coturn, with a simulated tablet or
with a physical one.

```text
console ──> Gate 127.0.0.1:3201 ──> Backend 127.0.0.1:3200 (an isolated copy)
                                         ┆ same TURN_AUTH_SECRET
console ─┐
tablet  ─┴> Turn <LAN address>:3478 ──> coturn (a temporary WSL distro)
```

| File | What |
|---|---|
| `lab.js` | `Backend`: restarted with another ICE configuration between scenarios. `Gate`: the console's way to the backend; it can hold, fail or change an `ice-config`, cut everything, or hold back what Socket.IO says. `Turn`: carries TURN to a coturn only this machine sees, counts its bytes, and can go silent |
| `scenarios.js` | A–D, F–M and Q with a simulated tablet (`tool/webrtc_watchdog/device_simulator.html`); one JSON record and the screenshots per scenario. E is C and D; N, O and P are in L and M |
| `tablet.js` | the same lab against a physical tablet, one step at a time over HTTP, because a person has to accept things on it |

The probe of `tool/ice_audit` only observes here: the configuration of the console
is the one its own code obtained.

## Safety rules

* An isolated copy of the backend over a disposable PostgreSQL. The scenarios
  register users and devices, and deactivate a technician. Never the shared backend,
  never Neon.
* TURN on a private address of this machine only, never on a public one nor behind a
  tunnel. Stop it when done.
* `--lab-env` is a JSON file outside the repository with `DATABASE_URL`,
  `JWT_SECRET_KEY`, `DEVICE_JWT_SECRET`, `TURN_AUTH_SECRET` (random) and
  `ADMIN_EMAIL` / `ADMIN_PASSWORD`. They reach the backend through its environment.
* Records hold what the console logs in debug, counts, states and candidate types. No
  password, token, SDP, candidate, address or credential. The credentials the backend
  issues are kept in memory, to check at the end of every scenario that they are not
  in the log, the screen, the storage, the URLs or the signaling of the console.

## Run

```bash
# 1. a copy of the backend, and its admin
git -C ../remote_control_backend archive origin/main | tar -x -C <copy>
(cd <copy> && npm ci && npx nest build)      # then npm run bootstrap:admin once

# 2. coturn, in a WSL distro imported from an Alpine minirootfs and unregistered at
#    the end (wsl --import, apk add coturn, wsl --unregister). turnserver -c <file>:
#      listening-ip, relay-ip   the distro's address
#      use-auth-secret          static-auth-secret=<TURN_AUTH_SECRET>
#      realm=…, fingerprint, no-tls, no-dtls, no-multicast-peers, user-quota=40
#    (with -n it would ignore the file, and ask nobody for credentials: Chrome then
#    gathers no relay candidate and says nothing)

# 3. the console, in debug: the scenarios read its log
flutter run -d web-server --web-hostname 127.0.0.1 --web-port 5173 \
  --dart-define=BACKEND_BASE_URL=http://127.0.0.1:3201

# 4. the scenarios (about 10 minutes; G waits for a 300 s credential to expire)
node tool/ice_turn/scenarios.js --lab-env <json> --backend-dir <copy> \
  --coturn <address of the distro> --bind <LAN address of this machine> \
  --socket-io <socket.io-client/dist/socket.io.min.js> --out <dir> [--only A,C]
```

With a tablet: a debug build of `remote_control_device` under another
`applicationId`, with `BACKEND_BASE_URL=http://<LAN address>:3200`, and

```bash
node tool/ice_turn/tablet.js --lab-env … --backend-dir … --coturn … --bind … \
  --out <dir> --accounts <json it writes, outside the repository>
curl 127.0.0.1:3014 -d '{"do":"newDevice"}'     # the steps are at the top of the file
```

Accessibility, the assistance and Android's screen sharing are accepted by a person on
the tablet. Nothing here presses them. The backend gives a `CONNECTING` session 120 s;
`{"do":"backend", …, "env":{"REMOTE_SESSION_CONNECTING_TTL_MS":"900000"}}` gives that
person more.
