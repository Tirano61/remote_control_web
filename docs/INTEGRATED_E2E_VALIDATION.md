# Integrated E2E validation on the T10A (WEB Prompt 34)

Android diagnostics, video, remote control, navigation, Wi-Fi loss, FINALIZAR
and history, together, on the physical tablet, on 2026-12-14. Times are UTC
(the console shows UTC−3).

Nothing below was simulated in an application. Where Android's battery service
was asked for a value (`dumpsys battery set`), it is said so: it sends a real
`ACTION_BATTERY_CHANGED` with a chosen level, and was reset afterwards.

## Environment

Isolated; nothing shared was touched: not Neon, not the backend on `:3000`
(same PID before and after), not the main checkouts, not the usual Android app.

| Piece | What |
|---|---|
| Backend | `remote_control_backend` `main` `08c3824` from `git archive`, its own `npm ci` + `nest build`, `node dist/main` on `127.0.0.1:3200` (a preload rewrote `listen('0.0.0.0')` to `127.0.0.1`; no backend code changed). Default lifecycle: heartbeat 10 s / 10 s, ACTIVE grace 60 s, CONNECTING TTL 120 s, Device JWT 24 h |
| Database | new disposable PostgreSQL 17.12 (`embedded-postgres`), `127.0.0.1:55434`, random password; deleted afterwards |
| Identities | random JWT secrets; admin from `bootstrap:admin`, technician from `POST /auth/register`; deleted afterwards |
| Tablet path | `http://192.168.18.101:3210` — a plain TCP forwarder bound to the host's LAN address only (an existing Windows rule for `node.exe`, no firewall change) → `remote_control_device`'s `tool/realtime_harness/fault_relay.js`, unmodified, no fault armed, `127.0.0.1:3211` → backend. A Wi-Fi cut therefore cuts the backend and the media alike |
| Console | this branch, `flutter run -d web-server` on `127.0.0.1:5173`, `BACKEND_BASE_URL=http://127.0.0.1:3200`, Chrome |
| ICE | no STUN on either end (`iceServers: 0`): host candidates on the LAN |
| APK | `remote_control_device` `main` `fafbf17` from `git archive`; `applicationId` `com.example.remote_control_device.p34test`, label *P34 prueba*, accessibility label *Control remoto de asistencia (P34 prueba)*; debug, `--build-name=1.4.34 --build-number=434`, `BACKEND_BASE_URL` = the forwarder. Enrolled as new device `271-956-208`; uninstalled afterwards |

Tablet: T10A `LSTT10M2026081504`, Android 16 (SDK 36), 1200×1920, Wi-Fi
*Dario2*, the only device on ADB (USB). Before the run: the usual app
`com.example.remote_control_device` 1.0.0 (1), last updated 2026-11-25
08:59:10, its accessibility service enabled; battery 100 %, USB, `status: 2`.

By hand on the tablet (the user): enabling the test app's accessibility
service, PERMITIR, the MediaProjection consent. By ADB: `install`,
`uninstall`, `am start` (never `force-stop`), `input` for the enrolment form,
SOLICITAR ASISTENCIA and CANCELAR SOLICITUD, `screencap`, `svc wifi`,
`dumpsys`, `logcat`. No mobile-mcp, no UiAutomation. One `input keyevent 3`
(HOME) was sent by mistake at ~14:56, after the capture it follows; it is not
counted as remote control.

The tablet filters application logs below *Error* (`persist.log.tag=E`), so its
Dart logs were not available; its own screen (`screencap`), `dumpsys` and the
relay's log stand in for them. The console's logs were timestamped by a hook in
the page; frames were counted with `requestVideoFrameCallback`, a pixel hash of
the `<video>` every 0.5 s and, for the second Wi-Fi cut, `getStats()`
(`framesReceived` / `framesDecoded`).

## Scenarios

| | Scenario | Result |
|---|---|---|
| A | Real diagnostics visible | **validated** |
| B | Request and local consent | **validated** |
| C | ACTIVE with real video | **validated** |
| D | Real authorised remote control | **validated** |
| E | Diagnostics published during the assistance | **validated** |
| F | Video and control after the publication | **validated** |
| G | PANEL / FICHA / HISTORIAL keep the session | **validated** |
| H | ACTUALIZAR reads, never asks the tablet | **validated** |
| I | Wi-Fi loss protects video and control | **validated** (see the note on the device's gates) |
| J | Authorised recovery after reconnecting | **validated** |
| K | FINALIZAR | **validated** |
| L | History | **validated** |
| M | Diagnostics with the tablet OFFLINE | **validated** |
| N | Responsive, TOMAR SOLICITUD | **validated**, fixed in this branch |
| O | HTTP 429 on the tablet | **not validated physically** (see below) |

### A. Real diagnostics

Activation 14:29:48.776 → login 49.087 → check-status 49.120 → socket 49.507 →
`POST /device/diagnostics` 14:29:54.180, `200 applied`, body
`{"appVersion":"1.4.34","appBuildNumber":"434","batteryLevel":100,"isCharging":true}`
and nothing else (no id, no client time). Android at that moment: `versionName
1.4.34`, `versionCode 434`, `dumpsys battery` level 100, `status: 2`
(CHARGING), USB powered. PostgreSQL: the same four values,
`diagnosticsReportedAt` 14:29:54.176 — the backend's reception time. Console:
row *100 % · Cargando · App 1.4.34 (434)*; detail *1.4.34 (434)*, *434*,
*100 % · Batería suficiente*, *Cargando*, *Último diagnóstico 14/12/2026
11:29*, *Reciente*.

### B. Request and consent

SOLICITAR ASISTENCIA 14:33:34.5 → `WAITING` on the board in realtime →
TOMAR SOLICITUD → `ASSIGNED` 14:33:49.101 (*ESPERANDO AL USUARIO*) → PERMITIR
by the user → `ACCEPTED` 14:34:17.551, `support-request:updated` 10 ms later →
*AUTORIZADA* and INICIAR ASISTENCIA.

### C. Video

INICIAR 14:34:38.474 (session created) → join accepted .612 → peer joined
.689 → offer relayed .810 → (consent dialog, by the user) → answer 44.439 →
ICE connected 44.526 → control channel open 44.536 → `ACTIVE` (`connectedAt`)
44.544 → **first frame 44.913**, 0.39 s after ICE. Android:
`TYPE_SCREEN_CAPTURE` for `p34test`. The picture was the tablet's screen, as
`screencap` showed it, and changed with it (home, app drawer, calculator, the
recording counter every second, the battery percentage).

### D. Remote control

Every command was checked on the tablet's real screen, not on the ACK:

| Command | ACK | On Android |
|---|---|---|
| Inicio | `home-1`, 72 ms | launcher in front (`topResumedActivity` SearchLauncher) |
| swipe up on the picture | `swipe-2`, 104 ms | app drawer open |
| tap on *Calculadora* | `tap-3` | calculator open |
| taps AC 7 + 2 = | confirmed | the display reads **9** (`screencap`) |
| Atrás | `back-13` | calculator closed |
| Recientes | `recents-14` | overview showing the calculator |

The first attempt at 7 + 2 = showed *2*: its first tap closed the calculator's
privacy tooltip. All taps were confirmed; the tablet did exactly what a finger
would have done.

### E, F. Diagnostics during the assistance

With video and control running, the level was set to 90 at 14:37:02.75
(`dumpsys battery set level 90`). Publication 14:37:08.365 — the 5 s settle —
`200 applied`, `{90, true}`; stored with `reportedAt` 14:37:08.361;
`updatedAt` unchanged; the session `ACTIVE`. The picture kept arriving (the
status bar in the video read *90 %*), and Atrás and Recientes afterwards were
executed by Android. Nothing in the console changed until it read again: a
publication emits no event (contract).

### G. Navigation with the assistance ACTIVE

PANEL (board below the assistance, *EN ASISTENCIA*) → FICHA of the same tablet
(one request: its history) → ACTUALIZAR → HISTORIAL (*Tienes una asistencia en
curso … sigue abierta*; one history read) → PANEL (back to the detail) → VER
ASISTENCIA → swipe, executed on Android. Throughout: one peer connection, one
offer, one join, one control channel; the `<video>` stayed attached and kept
receiving frames, even under the history; one MediaProjection, no new dialog,
one session row in PostgreSQL, still `ACTIVE`. This is the physical check WEB
Prompts 30 and 31 could not make.

### H. ACTUALIZAR

From the detail: exactly `GET /support-requests` + `GET /devices`; the detail
went from *100 %* to the stored *90 %*, *11:37*. The relay saw no request from
the tablet after it: ACTUALIZAR reads the backend and never asks the tablet to
measure.

### I, J. Wi-Fi loss and recovery

**Run 1** (14:40:23.893 Wi-Fi off, 44.6 s). During the cut the level was set
to 80, to leave a publication owed.

* Tablet, 9 s in: *Reconectando… · Control remoto: suspendido hasta confirmar
  con el servidor*.
* Console: last frame 14:40:23.705; ICE disconnected 29.663 → *Conexión
  interrumpida*, *Control remoto: no disponible*, the buttons disabled; failed
  39.589 → recovery 1/4: `GET /remote-sessions/current` (still live) and an
  offer into a room the tablet was not in.
* A click on the disabled Recientes and one on the picture sent nothing.
* Backend: presence lost at 14:40:41.623 (ping timeout); the session stayed
  `ACTIVE` (60 s grace).
* Wi-Fi on 14:41:08.487 → socket accepted 11.313 → the tablet's
  `GET /device/remote-sessions/current` 11.387: the same session `ACTIVE` →
  `peer-joined` 11.409 → recovery offer 11.429 → answer 11.631 → connected
  11.677 → control channel open 11.748.
* The owed publication (80 %) left at 14:41:33.263, `200 applied`: 22 s after
  the socket, which is the 60 s minimum counted from the attempt that failed
  during the cut (DEVICE Prompt 48 policy), not a fault. It came after the
  authority's REST read and after the peer had reconnected: diagnostics did not
  delay the recovery.
* Inicio afterwards: executed.

In run 1 the console attached the new video only at 14:41:48.856, 37 s after
ICE. The Chrome window was covered by another window at the time:
`requestAnimationFrame` measured ~2 per second without interaction (60 with),
so Flutter rebuilt the view late. **Run 2** repeated the cut with the window in
front (60 frames per second measured without interaction):

```text
14:53:29.732  Wi-Fi off           last picture change 29.677
14:53:36.509  ICE disconnected
14:53:42.475  presence offline (backend)
14:53:46.508  ICE failed -> recovery 1/4: REST read, offer, unanswered
14:54:01.826  recovery 2/4: offer, unanswered
14:54:17.081  Wi-Fi on
14:54:19.751  tablet socket accepted            (2.7 s)
14:54:19.838  tablet GET /current: ACTIVE, same session
14:54:19.895  peer-joined -> offer 19.947 -> answer 20.085
14:54:20.109  video attached
14:54:20.499  ICE connected; control channel open 20.511
14:54:21.492  transmission available
14:54:21.675  first new picture (<= 4.6 s after the Wi-Fi came back)
```

`getStats()` showed frames received and decoded from 14:54:21.742 on (~2 per
second: the recording counter). A swipe afterwards opened the app drawer on the
tablet; the same MediaProjection, no consent dialog.

What was seen of the tablet's gates is what its screen said (control suspended
until the server confirms) and the order of events (the picture and the control
came back after its REST read). With the network gone nothing could reach the
console anyway, so the cut itself cannot tell the gates apart from the outage;
they are covered by DEVICE Prompts 40–46.

### K. FINALIZAR

14:56:35: finalized locally .346, peer closed .352, renderer disposed .409,
`POST /remote-sessions/8b791a38…/close` `200` at .427, confirmed .473. Backend:
`CLOSED`, `endedBy TECHNICIAN`, `endedAt` 14:56:35.461; the request
`COMPLETED`. Tablet: `Media Projection: null`, the capture's foreground service
gone, the recording indicator gone, *El técnico finalizó la asistencia.*; its
`GET /current` answered `null`. Console: *Asistencia finalizada · Finalizada
por el técnico a las 11:56:35*, every `RTCPeerConnection` closed, no `<video>`.

Diagnostics kept working without an assistance: `dumpsys battery reset`
(14:57:30.469) gave back the real 100 %, published at 14:57:36.137,
`200 applied`, while the tablet stayed `READY`.

### L. History

HISTORIAL (one read): *T10A P34 prueba · 14/12/2026 11:34 · 21 min 50 s ·
Finalizada por: Técnico*. Detail: created 11:34:38, effective connection
11:34:44, end 11:56:35. PostgreSQL: `connectedAt` → `endedAt` = 1310.9 s. The
detail of the device listed it as well.

### M. Diagnostics OFFLINE

Wi-Fi off 14:57:51.101 → `lastDisconnectedAt` 14:58:10.667 (19.6 s: the
heartbeat) → the presence event made one `GET /devices` + one
`GET /support-requests`. Row: *Offline*, *Última desconexión detectada
14/12/2026 11:58*, *100 % · Cargando · App 1.4.34 (434)* kept. Detail: *La
tablet está desconectada: son los últimos valores que publicó*, *Última
conexión 11:54*, *Última desconexión detectada 11:58*. The Wi-Fi was turned
back on (socket 2.7 s later, no publication: nothing owed, no login). After
the final uninstall the backend wrote `lastDisconnectedAt` 15:09:49.089 and the
row showed *Offline · 12:09* with the last values. No date was invented: every
one shown came from the backend.

A report older than 15 minutes is called *Posiblemente desactualizado*
(the 80 % of 14:41 seen at 14:56), as designed in WEB Prompt 33.

### N. Responsive

Reproduced in Chrome at 420 px (same-origin iframe) with the real `WAITING`
request: TOMAR SOLICITUD in three lines. Fixed in this branch, see
[TECHNICIAN_DASHBOARD.md](TECHNICIAN_DASHBOARD.md#narrow-rows-the-action-on-one-line-web-prompt-34);
re-checked at 420 px: one line, its own size. Also found and fixed: the table
of the device detail's history cut *VER DETALLE* at a ~775 px window
([REMOTE_SESSION_HISTORY.md](REMOTE_SESSION_HISTORY.md#responsive)). Board,
detail, diagnostics, history and the request card were checked at 420, 775 and
1568 px with no overflow; the authorisation flow did not change.

### O. HTTP 429

Not verified on the tablet. The backend's limiter needs a second publication of
the same device within its window, and the tablet publishes at most once a
minute; producing one would mean changing the device's policy or publishing
with its Device JWT from somewhere else, and the relay can only synthesise a
status without the backend's `DEVICE_DIAGNOSTICS_RATE_LIMITED` body. It stays
covered by DEVICE Prompt 48's integration run against the real backend (G).

## Other observations

* At 14:33:04.7, while the user was in Android's accessibility settings, the
  tablet reset its socket (`ECONNRESET` from the tablet); it reconnected 6 s
  later and read REST again. Not reproduced; a `remote_control_device` matter,
  harmless here.
* An occluded Chrome window renders at ~2 frames per second, which delays what
  the console draws (run 1 above). Nothing is lost: the view catches up when
  the window is visible.

## Tests added

| File | What |
|---|---|
| `test/app/console/device_board_widget_test.dart`, group *P34* | TOMAR SOLICITUD at 420 / 400 / 360 px on one line and still the same assignment; drawn at its own size where the row has room; INICIAR and VER ASISTENCIA at 420 px (6) |
| `test/features/remote_session_history/presentation/history_results_layout_test.dart` | VER DETALLE never cut in the table from 640 to 1600 px, detail and console; cards unchanged (9) |
| `test/app/console/integrated_assistance_diagnostics_test.dart` | the journey above with fakes: ACTIVE with video and control, the same device's detail, ACTUALIZAR with new diagnostics, HISTORIAL and back — one peer, renderer, join and offer, control still working, exact reads; repeated navigation adds no listener; FINALIZAR afterwards closes once, releases everything, and the history shows it (3) |

`flutter analyze`: no issues. `flutter test`: 2443 passed. `flutter build web`:
built.

## Final state

* T10A: only `com.example.remote_control_device` 1.0.0 (1), last updated
  2026-11-25 08:59:10, unchanged; `enabled_accessibility_services` exactly as
  before (the usual app's service, bound); Wi-Fi on, connected to *Dario2*;
  battery real (reset), USB, 100 %; no `adb reverse`/`forward`; no
  MediaProjection.
* Host: backend, relay, forwarder, console server and PostgreSQL stopped; the
  database, secrets, exported copies and the test APK deleted; the technician
  signed out in Chrome and the tab closed; ports 3200, 3210–3212, 5173 and
  55434 free; the backend on `:3000` untouched.
