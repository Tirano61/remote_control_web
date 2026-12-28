# Remote session history — *Historial de asistencias*

WEB Prompt 30. The history of remote assistances in the technician console:
what it reads, how each filter reaches the backend, how dates and durations are
shown, and what the contract does not (yet) let it do.

The contract is `GET /remote-sessions/history` in
[backend/ENDPOINTS.md](backend/ENDPOINTS.md) (backend Prompt 39, `main`
`e2d356e`). The console around it is in
[TECHNICIAN_DASHBOARD.md](TECHNICIAN_DASHBOARD.md); the live assistance in
[SESSION_LIFECYCLE.md](SESSION_LIFECYCLE.md).

## Navigation

The header has a switch, **PANEL** / **HISTORIAL** — and **ADMINISTRACIÓN** for an
`admin`, see [DEVICE_ADMINISTRATION.md](DEVICE_ADMINISTRATION.md) — (icons only when
the title is narrow). It is not a router: both destinations are children of one
`IndexedStack` inside the same console page.

```text
DashboardPage (BLoCs, coordinator, socket)          ← unchanged lifetime
└ _ConsoleScaffold
  └ IndexedStack
    ├ 0 panel          assistance · summary · devices · requests
    ├ 1 history        built the first time HISTORIAL is pressed, then kept
    └ 2 device detail  while a device is selected (WEB Prompt 31)
```

From a device detail, **VER HISTORIAL COMPLETO** opens this history with the
filters *that device, closed* and leaves the detail open behind: PANEL returns
to it. See [Device detail](TECHNICIAN_DASHBOARD.md#device-detail-web-prompt-31).

* The panel stays mounted while the history is shown: the assistance, its
  `RTCPeerConnection`, its video renderer, its `control` channel and the console
  coordinator keep running. Only painting, pointer input and focus of the hidden
  child are suspended (`IndexedStack` → `Visibility` with `ExcludeFocus`, hit
  testing only on the visible child). Platform views (the `<video>`) stay in the
  DOM; nothing is paused or re-attached.
* Looking at the history never closes, pauses or re-reads the assistance. If one
  is live, the history shows *Tienes una asistencia en curso con …* with
  **VOLVER A LA ASISTENCIA**, which goes back to the panel and scrolls to it.
* Coming back to the history shows the same filters, page and rows. No request
  is made unless the technician's own session changed meanwhile (see
  *Freshness*).
* The header's **ACTUALIZAR** refreshes what is on screen: the panel lists, or
  the history page.
* An F5 starts on the panel, like any reload of the console: the history has no
  URL of its own (see *Limitations*).

## Contract used

```text
GET /remote-sessions/history?page&limit&status&deviceId&technicianId&dateFrom&dateTo
```

| Param | Sent | Value |
|---|---|---|
| `page` | always | 1–10000 |
| `limit` | always | 20, 50 or 100 (screen choice; contract 1–100) |
| `status` | always | `CLOSED` (default), `ACTIVE` or `CONNECTING` |
| `deviceId` | when a device is chosen | the device **UUID** — never `publicId` |
| `technicianId` | `admin` only, when a technician is chosen | the user UUID |
| `dateFrom` / `dateTo` | when a day is chosen | RFC 3339 with explicit offset |

Absent filters are left out, never sent empty; no other parameter is ever sent
(the backend answers `400` to an undocumented one). Each history row is its own
entity (`RemoteSessionHistoryEntry`), not a `RemoteSession`: it carries
`activeDurationSeconds` and its device has no presence. Rows are never fed into
the live assistance.

The DTO is strict on what the contract says is always present (`id`,
`supportRequestId`, `status`, `createdAt`, `device.id/publicId`,
`technician.id/name`, the four page numbers) and accepts `null` only where it is
documented (`connectedAt`, `endedAt`, `endedBy`, `activeDurationSeconds`,
`device.name`). Anything else is a malformed response and no row is shown.

## Roles

The scope is the backend's, decided from the User JWT:

| Role | Sees | UI |
|---|---|---|
| `tecnico` | own sessions only | subtitle *Tus asistencias*; no technician column, no technician filter; `technicianId` is **never** sent (the BLoC strips it) |
| `admin` (or both roles) | every technician | subtitle *Asistencias de todos los técnicos*; technician column and filter |
| anything else | — | cannot open the console (existing guard) |

A `403` (no technician role, or `REMOTE_SESSION_HISTORY_TECHNICIAN_FORBIDDEN`) is
shown inside the history as *Acceso denegado* and never signs out. A `401` goes
through the console's usual handling: session invalidated, login page. The
revocation policy of Prompt 28 is untouched.

## Filters

All filters are applied by the backend. No filter narrows a page already
received — that would look like a filter over the whole history while only
filtering 20 rows.

* **Estado**: *Finalizadas* (`CLOSED`, default), *Activas (ACTIVE)*,
  *Conectando (CONNECTING)*. One status per request, as the contract decides.
  `CONNECTING` and `ACTIVE` have different labels and chip colours.
* **Dispositivo**: a search box over the devices of `GET /devices` (the list the
  panel already reads), matching name, `publicId`, model and manufacturer, case
  and accent insensitive, and `publicId` by its digits (`473829` finds
  `473-829-440`) — the same matcher as the device board. Typing sends nothing;
  only picking a suggestion sets the filter, and only its UUID is sent. The
  chip shows *name · publicId*. A row's detail also offers **VER ASISTENCIAS DE
  ESTE DISPOSITIVO**, using the row's own device id.
* **Técnico** (`admin` only): the selector offers the technicians that appeared in
  authorized history rows received in this console (it grows as the admin browses).
  When it was made the backend had no endpoint that lists accounts; `GET /auth/users`
  exists since its Prompt 50 and the history does not use it yet. There is also **VER ASISTENCIAS DE ESTE TÉCNICO** in a row's detail.
  Both use ids the backend itself returned.
* **Desde / Hasta**: calendar days (see *Dates*). **Hasta** includes its whole
  day. A range with *Hasta* before *Desde* is refused locally, with a message and
  **no request**.
* **LIMPIAR FILTROS** goes back to `CLOSED`, no filter, page 1.

Every filter change goes back to page 1, drops the rows on screen at once and
asks again.

## Dates and time zones

Instants from the backend (UTC) are shown on the browser's clock:

```text
table    09/12/2026 11:00
detail   09/12/2026 11:00:30 (UTC−03:00)
header   "… · horas en UTC−03:00"
```

A picked day is converted by `LocalCalendar` (a port; `SystemLocalCalendar` in
the app, fixed or switching offsets in tests):

```text
Desde 01/12/2026  ->  dateFrom = local midnight of that day
                      2026-12-01T00:00:00-03:00
Hasta 07/12/2026  ->  dateTo   = local midnight of the NEXT day (exclusive bound)
                      2026-12-08T00:00:00-03:00
```

* The offset sent is the one in force on that very day, so a daylight saving
  change between the two bounds gives each its own offset.
* "Next day" is calendar arithmetic (`DateTime(y, m, d + 1)`), never `+24 h`:
  month and year rollover and 23/25-hour days are handled.
* Half-hour zones keep their minutes (`+05:30`).
* The backend filters on `createdAt` (when the assistance was started).
* The date picker offers days up to today and uses the calendar only (typing a
  date would follow the platform's US format).

## Pagination

Real backend pagination: `page`, `limit`, `total` and `totalPages` come from the
response, never counted locally, and the whole history is never downloaded.

```text
21–28 de 28 asistencias · Página 2 de 2      Filas por página [20 ▾]  ANTERIOR  SIGUIENTE
```

* Changing the page size goes back to page 1.
* Buttons wait while a request is in flight.
* A page past the last one (the data shrank between two requests) is not an
  error: *La página N ya no existe …* with **IR A LA PÁGINA X** / **IR A LA
  PRIMERA PÁGINA**.
* The backend's order (`createdAt` desc, `id` desc) is kept as received.

## Duration

`activeDurationSeconds` is used as the backend computed it: `endedAt −
connectedAt`, excluding the `CONNECTING` time.

| Value | Shown |
|---|---|
| `0`–`59` | `45 s` (a real connection of under a second is `0 s`) |
| `60`–`3599` | `3 min 20 s`, `15 min` |
| `≥ 3600` | `1 h 12 min`, `1 h` (seconds dropped) |
| `null`, `CLOSED`, no `connectedAt` | *No llegó a conectarse* |
| `null`, live session | *En curso* |
| `null`, any other case | *No disponible* |

`null` is never shown as `0 min`.

## Closed by

| `endedBy` | Shown |
|---|---|
| `TECHNICIAN` | Técnico |
| `DEVICE` | Dispositivo |
| `SYSTEM` | Sistema — the detail adds that the server does not record the reason (time limit, device absence, restart or account revocation) |
| `null` (live) | — |
| unknown | Desconocido |

No finer reason is invented: the backend stores only who closed.

## Detail

**VER DETALLE** (or a click on the row) opens a dialog built **from the history
row itself**: session id, request id, device name, alias and `publicId`, technician
(`admin`), status, creation, effective connection start, end, effective
duration, closing actor. Ids can be copied.

The name and the alias are the ones the device has **now**, not the ones of the day of the
assistance: the page and the dialog say so ([DEVICE_ALIAS.md](DEVICE_ALIAS.md)).

`GET /remote-sessions/:id` is never called: its ownership rule is stricter than
the history's, so an `admin` opening another technician's session would get a
`404` — or be tempted to widen a permission. There is no notes, recording,
screenshot or reason field, because the backend has none. There is no button to
connect to, resume or close a session from the history.

## Screen states

| State | Shown |
|---|---|
| Loading a new query | progress indicator; the rows of the previous query are gone |
| Refreshing the same query | its rows, with a thin progress bar |
| No history | *Todavía no hay asistencias registradas.* |
| No match | *Ninguna asistencia coincide con los filtros.* + LIMPIAR FILTROS |
| Invalid date range | the message, + LIMPIAR FILTROS, no request |
| Network / timeout / 5xx | specific message + **REINTENTAR** |
| Refresh failed | previous rows of the same query + error banner |
| `403` | *Acceso denegado* … (still signed in) |
| `401` | the console signs out (login page) |
| Page out of range | see *Pagination* |

A timeout (`connectionTimeout`, `sendTimeout`, `receiveTimeout`) is now a
`TimeoutFailure`, a subtype of `NetworkFailure`: every existing network handling
treats it as before, and the history can say *tardó demasiado* instead of *no se
pudo conectar*. Backend messages, stack traces and SQL never reach the screen.

## Freshness

There is no polling. The history is read:

1. the first time HISTORIAL is opened;
2. on **ACTUALIZAR** / **REINTENTAR**;
3. when the technician's **own** session changed (created, activated, closed —
   by FINALIZAR, by the tablet or by the backend).

(3) follows `RemoteSessionBloc`'s settled states (`OwnSessionChangeTracker`,
signature `id:STATUS` of the live session); it never subscribes to the socket nor
alters the realtime coordinators. Loading, a failed read and a close still being
confirmed are not changes, and a repeated state — e.g. a duplicated
`remote-session:closed` — is not either. While the history is hidden a change
only marks it stale; it is read once when shown again. A burst of changes during
a request is coalesced into a single extra read once it ends.

The backend notifies a technician only of their own sessions, so an `admin` does
not learn about other technicians' closes: ACTUALIZAR is the way.

## Concurrency and late answers

Each request gets a generation number; only the newest one's answer is applied.

| Case | Result |
|---|---|
| filter changed while a request is pending | old answer dropped; rows already cleared |
| quick page changes | only the last page is applied |
| page size changed | page 1, previous answers dropped |
| an older request fails after a newer one succeeded | ignored |
| leaving the history during a request | the BLoC lives with the console; the answer is kept for when it comes back |
| logout / revocation during a request | the BLoC is closed with the console; the answer goes nowhere |
| reactivation + new login | a new console, an empty history, a fresh first read |
| a session closes while the history is read | one coalesced re-read (visible) or stale mark (hidden) |

## Architecture

```text
features/remote_session_history/
  domain/   RemoteSessionHistoryEntry · Page · Filters · Request
            LocalCalendar (CalendarDay, ZonedInstant)
            RemoteSessionHistoryRepository · LoadRemoteSessionHistory
  data/     RemoteSessionHistoryRemoteDataSource (query) · DTO · RFC 3339
            RemoteSessionHistoryRepositoryImpl (token, 400/403 wording)
  presentation/
            RemoteSessionHistoryBloc (+ events, state)
            OwnSessionChangeTracker → ownSessionChanges(stream)
            format/history_labels.dart
            widgets/ filter bar · results (table/cards) · pagination · detail · section
app/console/history_view.dart       composes devices + live-session notice
app/console/dashboard_page.dart     ConsoleDestination, IndexedStack, header switch
core/error, core/network            TimeoutFailure / TimeoutApiException
features/devices/domain/search      deviceMatchesText (shared with the board)
```

Composition: `AppDependencies.remoteSessionHistoryRepository` (required) and
`localCalendar` (defaults to the system zone); the BLoC is created per console
by `createRemoteSessionHistoryBloc`, with `canFilterByTechnician = user.isAdmin`.

## History of one device (WEB Prompt 31)

The device detail reuses this feature with a second, short-lived
`RemoteSessionHistoryBloc`, created by `createDeviceHistoryBloc` with
`initialFilters: RemoteSessionHistoryFilters(device: …)`:

* every request carries `deviceId` (internal UUID) and `status=CLOSED`; a
  `tecnico` never sends `technicianId` (stripped from the initial filters too);
* the scope is the backend's: own interventions for a `tecnico`, every
  technician for an `admin`;
* `DeviceHistorySection` shows results, backend pagination, errors and the
  detail, with no filter bar and no way to widen the scope; `HistoryResults`
  drops the device columns (`showDevice: false`) and switches to a table from
  640 px; the detail dialog omits *Ver asistencias de este dispositivo*
  (`HistoryDetailActions.onFilterByDevice` is optional);
* its invalidations come from `ownSessionChanges(stream, initial: current)`, so
  opening it during an assistance is not taken for a change;
* it lives as long as the detail of that device: another device or leaving the
  detail closes it. `close()` drops the invalidation subscription synchronously
  and does not wait for its cancellation, so the bloc closes at once (this also
  applies to the general history).

## Responsive

* Results: a table from 900 px of content width, cards below it.
* Filters wrap; pagination splits into *page size* and *buttons* groups.
* Header: labelled switch when the title has ≥ 520 px, icons below, the switch
  alone under 230 px.
* No overflow at 1600, 1000 and 420 px (widget tests) nor at 420 px in Chrome.
* The **VER DETALLE** button of a table row shrinks instead of being cut when
  its column is narrower than it, which happened close to the breakpoints (the
  device detail at a ~775 px window showed *VER DETALL*; WEB Prompt 34). With
  room it is drawn as before. Checked between 640 and 1600 px
  (`history_results_layout_test.dart`) and in Chrome at 775 and 1568 px.

## Limitations

* **No technician list** in the contract: the `admin` filter only knows
  technicians seen in history rows (or set from a detail). Pending contract:
  an `admin`-only `GET` of technicians (id, name).
* **No deep link**: the history and its detail have no URL; an F5 returns to the
  panel. If one is added, a detail must be resolved through
  `/remote-sessions/history` (e.g. with the session's device and a narrow date
  range, then matching the id), never through `GET /remote-sessions/:id`.
* **`SYSTEM` without reason**: the backend stores only `endedBy`.
* **No realtime for other technicians**: an `admin` refreshes by hand.
* **Date picker in English** (month names): the app ships no Material
  localizations; adding `flutter_localizations` would change the whole app and
  was left out of this prompt. The picker is calendar-only to avoid the US typed
  format.
* Offset pagination: a session closing between two page requests can shift later
  pages by one, as the contract documents.

## Tests

```text
test/features/remote_session_history/data/history_contract_test.dart
test/features/remote_session_history/domain/history_dates_and_labels_test.dart
test/features/remote_session_history/presentation/remote_session_history_bloc_test.dart
test/features/remote_session_history/presentation/own_session_changes_test.dart
test/app/console/history_widget_test.dart
```

Request shape and query, documented response, nulls, malformed bodies, `400`,
`401`, `403`, `500`, three timeout kinds vs no connection; day boundaries at
−03:00, +05:30, UTC and across a DST change; invalid ranges; duration in
seconds, minutes, hours and `null`; `TECHNICIAN`/`DEVICE`/`SYSTEM`; first, next,
last and out-of-range page; filter and page-size changes; out-of-order answers;
close during a request; coalesced invalidations; navigation, roles, detail
without `GET /remote-sessions/:id`, logout and revocation during a request,
relogin, an `ACTIVE` assistance kept mounted, FINALIZAR, responsive.

## Validation in Chrome (2026-12-09)

Isolated environment; nothing shared was touched (no Neon, no backend on
`:3000`, no tablet). `remote_control_backend` `main` `e2d356e` exported with
`git archive`, its **own** `node_modules`, `node dist/main` on `127.0.0.1:3200`
over a **new** disposable embedded PostgreSQL 17.12 (`127.0.0.1:55432`);
`REMOTE_SESSION_CONNECTING_TTL_MS=5000` to obtain real `SYSTEM` closes, then
900000 for H. This branch by `flutter run -d web-server` on `localhost:5173`.
Temporary admin, two temporary technicians, seven enrolled test devices with
`/devices` sockets from a Node script. History produced only through the
contract: request → assign → accept → `POST /remote-sessions` → activate / close
by technician / close by device / TTL. 33 closed sessions (28 + 5), then 34.

| | Check | Seen |
|---|---|---|
| A | technician | own 28 only, no technician column; one `GET …?page=1&limit=20&status=CLOSED` |
| B | admin | 33 rows, both technicians; filter → `technicianId=<uuid>`, 5 rows; other technician's detail without `/remote-sessions/:id` |
| C | filters | `473829` → *Tablet Báscula 02 · 473-829-440* → `deviceId=<uuid>`; `status=ACTIVE` → no match; `dateTo=2026-12-10T00:00:00-03:00` (Hasta = today) → all; Hasta = yesterday → none; Desde > Hasta → message, no request |
| D | pagination | `1–20 de 28 · Página 1 de 2` → `page=2` → `21–28 de 28 · Página 2 de 2`, SIGUIENTE disabled; 50 → `limit=50&page=1`, `1–33 de 33` |
| E | detail | `SYSTEM`, *No llegó a conectarse*, created 11:00:30, ended 11:00:35 (the 5 s TTL), honest note, ids, no network request |
| F | time zone | API `14:00:30.789Z` shown `11:00:30 (UTC−03:00)`, matching the browser |
| G | revocation | `PATCH /auth/users/:id {isActive:false}` while reading → socket closed by the server → `check-status` 401 → login with the revocation notice, storage empty; reactivated → new login → panel first, fresh history read |
| H | navigation | live `CONNECTING` session: HISTORIAL shows the notice, `status=CONNECTING` lists it as *En curso*; back to the panel: still `CONNECTING` in the API, no close; FINALIZAR → `POST …/close` 200 `TECHNICIAN`; history (hidden) not read, then read **once** when shown |
| I | responsive | 1920 px table; 420 px (the app in a 420 px same-origin iframe, the Chrome window being maximized): icon switch, cards, wrapped pagination, readable detail, no overflow |

No exception in the browser console; logs carried only session ids. After the
run: 34 `CLOSED`, 0 `ACTIVE`, 0 `CONNECTING`; every temporary process stopped and
the isolated backend, its database and scripts deleted.
