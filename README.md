# remote_control_web

Flutter Web technician console of the remote support system.

Current stage: **Prompt 42 — faster CI/CD**.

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
remote control over that channel: tap, swipe, back, home, recents and text
history of assistances, device detail, Android diagnostics
administration of devices, for an admin: create, edit, enable, disable,
  activation codes, re-enrollment and deletion
administration of users, for an admin: list, create, activate, deactivate, delete
  (never the own account), and set a new password for any account, the own one
  included
one session per browser profile, followed by all of its tabs
the Balanzas Hook logo on the sign-in screens, and the corporate web icons
AYUDA, for every role: guides to add a scale, re-enroll a tablet, delete a scale
  (and when to re-enroll it instead) and solve common problems, static and in
  Spanish
```

The commands and what each one needs are in
[docs/CONTROL_CHANNEL.md](docs/CONTROL_CHANNEL.md); the administration, in
[docs/DEVICE_ADMINISTRATION.md](docs/DEVICE_ADMINISTRATION.md) and
[docs/USER_ADMINISTRATION.md](docs/USER_ADMINISTRATION.md).

To use two accounts at the same time, open each one in its **own browser profile**: the
tabs of one profile share a single session.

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
console makes no offer. (The administration of users needs its Prompt 50.) See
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
docs/backend/ENDPOINTS.md          REST contract (source of truth). Its first note says
                                   how the copy differs from the original
docs/backend/REALTIME.md           Socket.IO contract (source of truth)
docs/backend/ICE_TURN_CONFIGURATION.md
                                   STUN/TURN and its credentials, on the backend
docs/REALTIME.md                   How the console uses realtime: invalidations,
                                   coalesced refreshes, reconnection
docs/SECURITY_TOKEN_STORAGE.md     Why the User JWT lives in browser storage, and
                                   what the tabs that share it do
docs/TECHNICIAN_DASHBOARD.md       Panel layout, navigation, device board
docs/DEVICE_ALIAS.md               The alias of a device: where, who, lost answers
docs/DEVICE_APPLICATIONS.md        Balanzas Hook applications installed on a device
docs/DEVICE_ADMINISTRATION.md      ADMINISTRACIÓN: devices, activation codes,
                                   disabling, re-enrollment, limits (Prompt 39)
docs/USER_ADMINISTRATION.md        ADMINISTRACIÓN: accounts, passwords, two accounts
                                   at once, dialogs and the session, limits
                                   (Prompts 40 and 43)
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
                                   releases, rollback, browser cache (Prompt 38);
                                   SDK cache (Prompt 42); one job, pull requests
                                   run the tests their changes reach, minutes
docs/CORPORATE_BRANDING.md         Logo, web icons, where they come from and how
                                   to regenerate them (Prompt 41)
docs/DEVICE_ONBOARDING_GUIDE.md    The manual of AYUDA (adding a scale, re-enrolling,
                                   troubleshooting) and how to update it (Prompt 44)
```

The copied contracts are never edited to fit the client: they have to be updated
in `remote_control_backend` and copied again. The last copy is of its `main`
`1a776af` (2026-12-18).
