# remote_control_web

Flutter Web technician console of the remote support system.

Current stage: **Prompt 5 — `RTCPeerConnection` and the `control` data
channel**.

Implemented so far:

```text
technician/admin authentication and session restore
devices and support requests, with assignment
remote sessions: create, recover, close
/technicians Socket.IO connection
remote-session:join, with its peerJoined readiness
remote-session:peer-joined
remote-session:closed
device:presence-updated (re-reads devices and support requests)
webrtc:offer / webrtc:answer / webrtc:ice-candidate relay
RTCPeerConnection (flutter_webrtc), technician side as the offerer
the control RTCDataChannel
the tablet's screen, received as remote video
remote control over that channel: tap, swipe, back, home and recents
```

Not implemented yet: recent apps and text input. The commands and what each one
needs are in [docs/CONTROL_CHANNEL.md](docs/CONTROL_CHANNEL.md).

The WebRTC decisions that are not part of the backend contract — offerer role,
readiness, ICE/TURN, candidate ordering, teardown — are written down in
[docs/WEBRTC.md](docs/WEBRTC.md).

## Backend URL

The backend host lives in a single place, `lib/core/config/app_config.dart`,
and is provided at compile time:

```bash
# local development (default when the define is omitted)
flutter run -d chrome --web-port=5173 --dart-define=BACKEND_BASE_URL=http://localhost:3000

# Dev Tunnel, no code change needed
flutter run -d chrome --web-port=5173 --dart-define=BACKEND_BASE_URL=https://w4qb7jsw-3000.brs.devtunnels.ms
flutter build web --dart-define=BACKEND_BASE_URL=https://w4qb7jsw-3000.brs.devtunnels.ms
```

The Socket.IO URL is **derived from the same define**: the backend serves
`/technicians` on the same host and port as the HTTP API, so there is no second
URL to configure.

Production builds come from `config/production.json` (`APP_ENVIRONMENT=production`):
there is no default URL, it has to be `https://`, and a build that breaks the rules
shows an error instead of the console. GitHub Actions builds, checks and deploys it:
[docs/GITHUB_ACTIONS_DEPLOYMENT.md](docs/GITHUB_ACTIONS_DEPLOYMENT.md).

```bash
flutter build web --release --dart-define-from-file=config/production.json \
  --no-web-resources-cdn --csp     # what infra/web/ci/build-web.sh runs
```

## ICE / STUN / TURN

Nothing to configure here. The backend gives the ICE servers of each negotiation,
with temporary TURN credentials when it has a TURN server
(`GET /remote-sessions/:id/ice-config`; its variables are in
[docs/backend/ICE_TURN_CONFIGURATION.md](docs/backend/ICE_TURN_CONFIGURATION.md)).
**The backend has to be at its Prompt 42 or later**: without that route the
console makes no offer. See
[docs/ICE_TURN_INTEGRATION.md](docs/ICE_TURN_INTEGRATION.md).

For development, a STUN server can be given to a build. It only counts when the
backend answers that it has none:

```bash
flutter run -d chrome --web-port=5173 --dart-define=WEBRTC_STUN_URL=stun:stun.l.google.com:19302
```

There is no define for TURN: a credential compiled into a web bundle is public.

`--web-port=5173` is not optional during development: CORS for both HTTP and
Socket.IO is configured on the backend, which allows `http://localhost:5173`.
A random port would be refused by the backend, not by this application, and
CORS is never changed from here.

## Verification

```bash
flutter analyze
flutter test
flutter build web
```

## Documentation

```text
docs/backend/ENDPOINTS.md          REST contract (source of truth)
docs/backend/REALTIME.md           Socket.IO contract (source of truth)
docs/backend/ICE_TURN_CONFIGURATION.md
                                   STUN/TURN and its credentials, on the backend
docs/REALTIME.md                   How the console uses realtime: invalidations,
                                   coalesced refreshes, reconnection
docs/SECURITY_TOKEN_STORAGE.md     Why the User JWT lives in browser storage
docs/TECHNICIAN_DASHBOARD.md       Panel layout, navigation, device board
docs/REMOTE_SESSION_HISTORY.md     Historial de asistencias: filters, roles,
                                   dates, pagination, duration, detail
docs/SESSION_LIFECYCLE.md          Remote session lifecycle decisions
docs/WEBRTC.md                     WebRTC decisions of the technician side
docs/WEBRTC_WATCHDOG.md            Why no negotiation waits for ever
docs/ICE_TURN_INTEGRATION.md       ICE servers per negotiation, TURN credentials,
                                   the transport shown to the technician
docs/WEBRTC_CONNECTIVITY_AUDIT.md  What connects across which networks (Prompt 35)
docs/INTEGRATED_E2E_VALIDATION.md  Diagnostics, video, control, navigation and
                                   Wi-Fi loss together on the T10A (Prompt 34)
docs/GITHUB_ACTIONS_DEPLOYMENT.md  Production build, CI/CD, the VPS, Nginx,
                                   releases, rollback, browser cache (Prompt 38)
```

The copy of `REALTIME.md` in this repository does not document `peerJoined`
nor `remote-session:peer-joined` yet, although the backend implements them and
this client consumes them. The copied contract is never edited to fit the
client: it has to be updated in `remote_control_backend` and copied again. See
the last section of [docs/WEBRTC.md](docs/WEBRTC.md).
