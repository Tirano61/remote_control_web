# Establishment watchdog scenarios (WEB Prompt 36)

Test tooling behind `docs/WEBRTC_WATCHDOG.md`. **Nothing in `lib/` imports it and
it is not part of `flutter build web`.** It runs the technician console in real
Chrome, with real WebRTC on both ends, against an **isolated** backend, and
blocks the negotiation in the ways the watchdog exists for.

| File | What |
|---|---|
| `device_simulator.html` | A stand-in for the tablet: the real contract (`/devices`, `remote-session:join`, `webrtc:*`) and a real answerer that sends a painted canvas. It can answer late, send only addresses nobody owns, or answer an offer with the answer of another one |
| `scenarios.js` | Creates temporary identities, walks a support request up to a `RemoteSession`, opens the console and runs scenarios A–L; writes one JSON record and the screenshots per scenario |
| `console_page.js` | The console in a page of its own: its debug log, its requests, what is on screen, a press |
| `cdp.js` | The little of the DevTools Protocol it needs. No dependency (Node 22+) |

The simulator, `console_page.js` and `cdp.js` are also used by `tool/ice_turn`
(WEB Prompt 37).

`tool/ice_audit` (WEB Prompt 35) provides the probe that overrides the console's
`RTCConfiguration` from outside, and the TURN fixture of D and E.

## Safety rules

* `scenarios.js` refuses any backend, console or fixture URL that is not a
  loopback address. Use a backend of its own over a disposable PostgreSQL: it
  registers users and devices, and **deactivates a technician** (H).
* It launches its own headless Chrome with throwaway profiles; the browser you
  use is never touched.
* Records hold what the console logs in debug, request counts and states. No
  password, token, SDP, candidate, address or TURN credential.
* Bind the TURN fixture to a LAN address of this machine, never to a public one,
  and stop it when done.

## Run

```bash
# the isolated backend on 127.0.0.1:3200, with CORS_ORIGINS and
# SOCKET_IO_CORS_ORIGINS including http://127.0.0.1:5173 and :5180

# the console, in debug (the scenarios read its debug log), through the proxy
# that scenarios.js opens on :3201 so that the console alone can lose its socket
flutter run -d web-server --web-hostname 127.0.0.1 --web-port 5173 \
  --dart-define=BACKEND_BASE_URL=http://127.0.0.1:3201

node tool/ice_audit/ice_audit_server.js --bind <IPv4 of this host>   # D and E

node tool/webrtc_watchdog/scenarios.js \
  --admin <json: {"admin": {"email": …, "password": …}}> \
  --socket-io <path to socket.io-client/dist/socket.io.min.js> \
  --out <results dir> [--only A,D] [--chrome <path to chrome.exe>]
```

The whole run takes about 15 minutes: the times are the production ones.
