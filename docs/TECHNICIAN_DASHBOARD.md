# Technician dashboard — device board and activity summary

WEB Prompt 29. How the main screen of the technician console is organised,
where every figure comes from, and what the backend does not (yet) let it show.
The detail of one device (WEB Prompt 31) is in
[Device detail](#device-detail-web-prompt-31), and the applications installed on it in
[DEVICE_APPLICATIONS.md](DEVICE_APPLICATIONS.md); its alias, in
[DEVICE_ALIAS.md](DEVICE_ALIAS.md).

The contracts are [backend/ENDPOINTS.md](backend/ENDPOINTS.md) and
[backend/REALTIME.md](backend/REALTIME.md). Realtime handling is in
[REALTIME.md](REALTIME.md); the assistance itself in
[SESSION_LIFECYCLE.md](SESSION_LIFECYCLE.md).

## Layout

```text
┌ App bar ─ REMOTE CONTROL [PANEL|HISTORIAL|AYUDA] · ACTUALIZAR · SALIR ──┐
│ ASISTENCIA REMOTA            only while a session is live, full width   │
│ ┌ conectados ┐┌ desconectados ┐┌ solicitudes pend. ┐┌ tus asistencias ┐ │
│ DISPOSITIVOS (3/5)                     │ SOLICITUDES DE ASISTENCIA (2/5) │
│  search · Todos · Conectados ·         │  WAITING queue, assigned to me, │
│  Desconectados · En asistencia         │  other technicians, history     │
│  one row per device                    │                                 │
└─────────────────────────────────────────────────────────────────────────┘
```

* Content width ≥ 1180 px: devices and requests side by side. Below: stacked,
  devices first.
* Content is capped at 1440 px.
* The summary has 4 tiles per row from 880 px, 2 from 440 px, otherwise 1.
* A device row lines its parts up from 620 px and stacks them below that.
* Long names and labels are cut with an ellipsis. Nothing overflows down to
  400 px wide (checked in widget tests and in Chrome).

### Navigation

The header switch **PANEL / HISTORIAL** (WEB Prompt 30) moves between the panel
and the history of assistances. Both are children of one `IndexedStack` in the
same console page: there is no router, and the panel — with the assistance, its
video, its remote control and the coordinator — stays mounted while the history
is shown. See [REMOTE_SESSION_HISTORY.md](REMOTE_SESSION_HISTORY.md#navigation).

Inside the panel, all of it happens on one page, by scrolling, except the
detail of a device (WEB Prompt 31), which is a third child of the same
`IndexedStack`:

```text
IndexedStack
├ 0 panel          assistance · summary · devices · requests   (always mounted)
├ 1 history        built on first HISTORIAL, then kept
├ 2 device detail  exists while a device is selected (DeviceDetailCubit)
├ 3 administration built on first ADMINISTRACIÓN, then kept; `admin` only
└ 4 help           built on first AYUDA, then kept, with its guide
```

The detail belongs to the place it was opened from: the switch keeps naming it
while the detail is open, the other places leave it open behind, and coming back
finds it as it was. Opened from the panel, that is **PANEL**.

An `admin` has a third segment, **ADMINISTRACIÓN**, with the devices (WEB Prompt 39)
and the [users](USER_ADMINISTRATION.md) (WEB Prompt 40), and an
ADMINISTRACIÓN block in the detail of a device. For a `tecnico` nothing changed.
See [DEVICE_ADMINISTRATION.md](DEVICE_ADMINISTRATION.md).

Every role has a last segment, **AYUDA** (WEB Prompt 44): the manual of the console,
static, with a back button to the place it was opened from. While it is on screen
ACTUALIZAR is disabled. The header measures its labels with the font it is drawn with
to choose between labels and icons, and the product name gives way first. See
[DEVICE_ONBOARDING_GUIDE.md](DEVICE_ONBOARDING_GUIDE.md).

| Control | Effect |
|---|---|
| Tile *Dispositivos conectados* / *desconectados* | selects that filter and scrolls to the board |
| Tile *Solicitudes pendientes* | scrolls to the request queue |
| Tile *Tus asistencias activas* | with a live session it scrolls to the assistance; without one it selects *En asistencia* |
| Row button **VER ASISTENCIA** | scrolls to the open assistance |
| Row body, or its **›** button (*Ver ficha del dispositivo*) | opens the device detail |
| Detail **VOLVER AL PANEL** | closes the detail; board, search, filter and scroll as left |
| Detail **VER ASISTENCIA** / **VOLVER A LA ASISTENCIA** | closes the detail, panel, scrolls to the assistance |
| Detail **VER HISTORIAL COMPLETO** | HISTORIAL filtered by that device; PANEL returns to the detail |
| **AYUDA** in the header of DISPOSITIVOS (*Cómo agregar una balanza*) | the help on *Agregar una balanza nueva*; **VOLVER AL PANEL** returns to the board as it was |

## Data available

| Need | Source | Notes |
|---|---|---|
| Devices, name, id, model, manufacturer, Android | `GET /devices` | whole list, newest first, **not paginated**, no query parameters |
| ONLINE / OFFLINE | `Device.isOnline` of `GET /devices` | backend presence, computed per request |
| Disabled device | `Device.isActive` | shown with a block icon |
| Request per device | `GET /support-requests` (whole list) | active = `WAITING`, `ASSIGNED`, `ACCEPTED`. At most one per device |
| Own live session | `GET /remote-sessions/current` | only the session of the signed-in technician |
| Last connection, last detected disconnection | `Device.lastConnectedAt`, `Device.lastDisconnectedAt` of `GET /devices` | since WEB Prompt 32 (BACKEND Prompt 40); history only, never presence — see [Presence timestamps](#presence-timestamps-web-prompt-32) |

The board makes **no request of its own**. It reuses the three reads the console
already did before this prompt. Search and filters work on that list in memory.
That is not "downloading the whole database to filter": `GET /devices` is the
only device read the contract offers, and the console already needed it.

## Row states

Presence and assistance are two separate indicators.

| Presence | Meaning |
|---|---|
| **Online** | connected to the backend (`isOnline: true`). It authorises nothing |
| **Offline** | no live connection |

| Assistance badge | When | Action |
|---|---|---|
| — | no active request | none: an online device without a request offers nothing |
| SOLICITA ASISTENCIA | `WAITING` | **TOMAR SOLICITUD**, disabled while offline |
| ESPERANDO AL USUARIO | `ASSIGNED` to me | none: the user has to accept on the tablet |
| AUTORIZADA | `ACCEPTED` by me, no session | **INICIAR ASISTENCIA**. Hidden if I already have a live session elsewhere, with a note |
| CON OTRO TÉCNICO | `ASSIGNED`/`ACCEPTED` owned by someone else | none. Note: "Atendida por …" |
| CONECTANDO | my session is `CONNECTING` | **VER ASISTENCIA** |
| EN ASISTENCIA | my session is `ACTIVE` **and** its last read succeeded | **VER ASISTENCIA** |
| SIN CONFIRMAR | my session is `ACTIVE`, but the last read failed | **VER ASISTENCIA** |

EN ASISTENCIA is only used for a session the backend confirmed. `ACCEPTED`
does not imply a session exists. Another technician's session is never visible,
so the badge for that case says *con otro técnico*, never *en asistencia*.

A `CLOSED` session, and one that FINALIZAR is closing (`RemoteSessionEnding`),
are not live. Their device leaves EN ASISTENCIA at once and has no VER
ASISTENCIA. While the close is still being confirmed, INICIAR ASISTENCIA stays
disabled: `StartAssistanceButton` is busy.

Every action is an existing flow, sent to the BLoC that owns it:
`SupportRequestAssignRequested` and `RemoteSessionCreateRequested`. The board
widget is the same `StartAssistanceButton` the request card uses. Nothing skips
request → assignment → acceptance on the tablet → session.

If the support queue could not be read, rows show no assistance badge rather
than a guessed one.

## Search and filters

* Search matches name, alias, `publicId`, model and manufacturer. It ignores case and
  accents (`nandu` finds *Ñandú*).
* The `publicId` also matches by its digits: `132491`, `132 491` and `132-491`
  all find `132-491-092`. Text that mixes letters and digits is not reduced to
  its digits.
* Filters: **Todos**, **Conectados**, **Desconectados**, **En asistencia**.
  En asistencia means my live session (`CONNECTING` or `ACTIVE`). The backend
  exposes no one else's sessions.
* Search and filter combine (both must match). Each chip shows how many rows it
  would show with the current text.
* The text and the filter live in `DeviceBoardCubit`, so they survive every
  reload of the list. A device that changes presence enters or leaves the
  filter by itself.
* Empty states:

  | State | Shown as |
  |---|---|
  | Loading | progress indicator |
  | Load error | message with REINTENTAR |
  | Refresh error | last rows plus a banner; the device tiles say *Puede estar desactualizado* |
  | No devices | *Todavía no hay dispositivos registrados.* |
  | No match | message with **LIMPIAR FILTROS**, which also empties the search box |

## Activity summary

| Tile | Value | Unknown when |
|---|---|---|
| Dispositivos conectados | rows with `isOnline` | `GET /devices` not loaded or failed |
| Dispositivos desconectados | rows without it | same |
| Solicitudes pendientes | distinct `WAITING` request ids | `GET /support-requests` not loaded or failed |
| Tus asistencias activas | 0 or 1 | `GET /remote-sessions/current` not answered yet, or failed |

An unknown value is shown as **—**, never estimated. Because `GET /devices`
returns everything, the device totals are whole, never a page. Duplicated rows
are counted once.

## Realtime

Nothing new on the socket. `TechnicianConsoleCoordinator` already turns every
notification into a REST reload. The board follows those reloads because it is
derived from the BLoCs:

| Trigger | Reload | What the board shows |
|---|---|---|
| `device:presence-updated` | `GET /devices` + `GET /support-requests` | presence, filters, tiles |
| `support-request:queue-updated` | `GET /support-requests` | a new or cancelled `WAITING` request |
| `support-request:updated` | `GET /support-requests` | ASSIGNED → AUTORIZADA / history |
| `remote-session:active` / `:closed` | `GET /remote-sessions/current` | CONECTANDO → EN ASISTENCIA → none |
| reconnection | all three | everything missed while the socket was down |

There is no polling. In Chrome, 20 s with nothing happening produced no request.

`DevicesBloc` and `SupportRequestsBloc` keep one GET in flight and coalesce
extra triggers. So an old answer cannot overwrite a newer one, and the board
cannot either: every rebuild reads the current state of all three BLoCs, so the
order in which they answer does not matter.

## Architecture

```text
lib/app/console/device_board/          composition layer: it combines features
  device_board_entry.dart              DeviceAssistance, DeviceBoardAction, row
  device_board_builder.dart            pure: devices + requests + session -> rows
  device_board_query.dart              pure: search, filters, counts
  activity_summary.dart                figures, nullable when unverifiable
  device_board_cubit.dart / _state     listens to 3 BLoCs, owns the query only
  widgets/activity_summary_bar.dart
  widgets/device_board_section.dart    search box, chips, states
  widgets/device_board_tile.dart       one row, its action
```

* The board lives in `app/console`, not in `features/devices`, because it
  combines three features. `devices`, `support` and `remote_session` still do
  not import each other.
* There is no second presence state: the cubit stores only the query. Its rows
  are recomputed from `DevicesBloc` on every change.
* `close()` cancels the three subscriptions before closing. Signing out or being
  revoked disposes it with the rest of the console.
* `DevicesSection` (the old table) was removed. `StartAssistanceButton` gained
  `keyPrefix` and `padding` so that it can also sit inside a row.

## Backend limitations / pending contracts

1. **Last connection.** Solved by BACKEND Prompt 40: `lastConnectedAt` and
   `lastDisconnectedAt` are shown since WEB Prompt 32. There is still no "last
   seen" while a device is online (the backend does not write on heartbeats),
   and `updatedAt` is still not a connection time.
2. **Other technicians' sessions.** Only `GET /remote-sessions/current` (my own)
   exists. A global *asistencias activas* figure or an *en asistencia con otro
   técnico* state would need a new endpoint.
3. **Server-side search, filters and paging** for `GET /devices`. None exist.
   Today the whole list is read once and filtered in memory. With a very large
   fleet this would need `?q=`, `?online=` and a paginated envelope with a
   total.
4. **Presence on more than one backend instance.** Presence is held in memory
   per instance (documented by the backend). That is still the assumption.

## Tests

| File | Tests | Covers |
|---|---|---|
| `test/app/console/device_board/device_board_builder_test.dart` | 19 | rows, duplicates, presence from `/devices` only, request states, other technician, terminal and unknown statuses, newest request wins in any order, live / unverified / CLOSED session, session placed by its request, second accepted request blocked |
| `test/app/console/device_board/device_board_query_test.dart` | 9 | search fields, accents, `publicId` digits, filters, combination, counts |
| `test/app/console/device_board/device_board_cubit_test.dart` | 14 | loading / failure / retry / outdated, unknown queue, presence change, session start and SYSTEM close, source order, query kept across reloads, subscriptions cancelled on close |
| `test/app/console/device_board_widget_test.dart` | 38 | whole console with fakes, items 1–22 of the prompt (see below) |

The widget test covers:

* initial list, ONLINE and OFFLINE;
* active, connecting and unconfirmed session;
* search, filters, their combination, empty data;
* REST error, outdated figures, retry;
* Socket.IO reconnection, presence change, queue;
* TOMAR and INICIAR from the board;
* SYSTEM close, FINALIZAR, revocation of the device and of the technician;
* duplicates, out-of-order responses;
* navigation;
* five screen sizes from 1920 to 400 px;
* dispose on sign-out;
* 75 devices without paging.

`dashboard_widget_test.dart` was adapted from the old table to the board. The
tests of WEB Prompts 23–28 are unchanged and pass.

## Device detail (WEB Prompt 31)

### Design decision

The detail is a **view inside the console**, the third child of the console's
`IndexedStack` — not a route, a dialog or a side panel:

* the panel (assistance, `RTCPeerConnection`, video, `control` channel,
  coordinator) stays mounted behind it, exactly like behind the history;
* there is no second navigation system: the same state-driven stack as
  PANEL / HISTORIAL, with no URL (an F5 returns to the panel, as for the
  history);
* a side panel would compete for width with a two-column board and fail on a
  narrow window; a dialog cannot host a paginated history and its own detail
  dialog comfortably.

### Data and authority

```text
DevicesBloc ─┐
SupportRequestsBloc ─┼─► DeviceBoardCubit ─► DeviceDetailCubit ─► DeviceDetailView
RemoteSessionBloc ─┘        (P29 rows)        (selected id → its row)
RemoteSessionBloc.stream ─► ownSessionChanges(initial: current) ─┐
GET /remote-sessions/history?deviceId=… ◄─ RemoteSessionHistoryBloc (one per detail)
```

* **No new source of authority.** `DeviceDetailCubit` picks the row of the
  selected device from `DeviceBoardCubit` — the same `DeviceBoardEntry` the
  board shows — so presence, assistance and action can never differ between
  the board and the detail. It makes no request and opens no socket.
* **No `GET /devices/:id`.** `GET /devices` (not paginated) already holds every
  field of the device and is kept fresh by the coordinator's reloads; a second
  read would only add a source that could disagree.
* **Fields shown**, all from `GET /devices`: name, `publicId` (large,
  selectable, *Copiar*), manufacturer, model, Android version, registered app
  version (*Versión registrada* since WEB Prompt 33: the declared one, not
  verified by the tablet — the installed one is in
  [DIAGNÓSTICO ANDROID](#android-diagnostics-web-prompt-33)), administrative
  state (`isActive`), registration (`createdAt`), last change of
  the record (`updatedAt`), internal UUID (technical data, with a note that it is
  not the id the user reads). A `null` field reads *Sin nombre asignado*,
  *No informado* or *No informada*; nothing is guessed.
* **`updatedAt` is not a last connection.** It is labelled *Última modificación
  del registro — no indica conexión ni actividad*. Until WEB Prompt 32
  *Última conexión* read *No disponible*; it now shows `lastConnectedAt`, next
  to *Última desconexión detectada* (`lastDisconnectedAt`) — see
  [Presence timestamps](#presence-timestamps-web-prompt-32).

### States

The assistance badge, note and action are shared with the board
(`device_assistance_widgets.dart`), driven by `DeviceBoardEntry.assistance`:

| State | Badge | Action |
|---|---|---|
| no active request (queue read) | *Sin solicitud de asistencia* | — |
| queue not readable | *Desconocida: no se pudo leer la cola…* | — |
| `WAITING` | SOLICITA ASISTENCIA | TOMAR SOLICITUD (disabled when offline) |
| `ASSIGNED` to me | ESPERANDO AL USUARIO | — |
| `ACCEPTED` by me, no session | AUTORIZADA | INICIAR ASISTENCIA (not while another session of mine is live) |
| request of another technician | CON OTRO TÉCNICO, *Atendida por …* | — |
| my session `CONNECTING` | CONECTANDO | VER ASISTENCIA |
| my session `ACTIVE`, confirmed | EN ASISTENCIA | VER ASISTENCIA |
| my session `ACTIVE`, last read failed | SIN CONFIRMAR | VER ASISTENCIA |

The related request adds its status sentence, its age and, when assigned, the
technician's name. ONLINE alone offers nothing and says so (*Estar en línea no
autoriza el control remoto*). A `CLOSED` session is never live, so it never
offers VER ASISTENCIA. A disabled device (`isActive: false`) shows
DESHABILITADO and a note.

### Actions

The three actions are the existing flows, dispatched to the BLoCs that own
them: `SupportRequestAssignRequested` (`POST /support-requests/:id/assign`, no
technician id sent), `StartAssistanceButton` (`POST /remote-sessions`, only for a
request the tablet `ACCEPTED`), and "view" (closes the detail and scrolls to the
assistance). Nothing in the detail can start a session without consent, close a
session, or send a remote-control command.

### History of the device

* One `RemoteSessionHistoryBloc` per opened detail, created with
  `initialFilters: RemoteSessionHistoryFilters(device: …)`: every request —
  first page, other pages, page size, retries, invalidations — carries
  `deviceId=<internal UUID>` and `status=CLOSED`. Paging is the backend's.
* **Permissions** are the backend's: a `tecnico` gets only their own
  interventions (subtitle *Tus asistencias finalizadas con este dispositivo*), an
  `admin` those of every technician. `technicianId` is never sent.
* Columns: date, technician, effective duration, status, closed by,
  VER DETALLE (no device columns: they would repeat themselves). The detail is
  the Prompt 30 dialog, built from the authorized row; `GET /remote-sessions/:id`
  is never called; *Ver asistencias de este dispositivo* is not offered there.
* **VER HISTORIAL COMPLETO** sets the general history's filters to *this device,
  closed* (the same query as the detail, now with every filter available) and
  switches to HISTORIAL. Other filters of the general history are replaced on
  purpose, so both screens start from the same rows.
* The bloc is keyed by device: changing device or leaving the detail closes it,
  so a late answer for the previous device goes to a closed bloc.

### Realtime

Nothing new is subscribed. The detail follows the board, which follows the
reloads the coordinator already does on `device:presence-updated`,
`support-request:*`, `remote-session:*`, a reconnection and FINALIZAR. Its
history follows `ownSessionChanges`, started from the **current** session state
so that opening a detail during an assistance does not count as a change; a
created, activated or closed session of this technician (FINALIZAR, tablet,
`SYSTEM`, revocation) re-reads it once while visible, or marks it stale while
hidden. A revoked device (`PATCH /devices/:id isActive:false`) appears offline,
DESHABILITADO and without any action as soon as the board re-reads.

### Errors

| Case | Behaviour |
|---|---|
| device not in `GET /devices` (deleted / unknown id) | *Este dispositivo ya no figura en el servidor*; last known data and history kept, presence *desconocida*, no action; never seen → *no existe o ya no está registrado* |
| `GET /devices` failed on first load | error with REINTENTAR |
| a refresh of `GET /devices` failed | banner, last data kept |
| history 403 / 503 / timeout / network | inside the history block, REINTENTAR; still signed in |
| history 401 | the usual sign-out (`UserSessionInvalidated`) |
| empty history | *Todavía no tienes asistencias finalizadas con este dispositivo* (admin: *Este dispositivo todavía no tiene…*) |
| page beyond the last | *La página N ya no existe* + IR A LA PÁGINA |
| answers out of order | generation check + bloc per device |

### Responsive

* Content width ≥ 1100 px: status, Android diagnostics (WEB Prompt 33) and
  data on the left (5/12), history on the right (7/12). Below: header, status
  and actions, diagnostics, data, history, stacked.
* The history uses a table from 640 px of block width (no device columns),
  cards below.
* No overflow at 1600, 1000 and 420 px (widget tests) nor at 420 px in Chrome.
* Its table rows never cut **VER DETALLE** (WEB Prompt 34, see
  [REMOTE_SESSION_HISTORY.md](REMOTE_SESSION_HISTORY.md#responsive)).

### Limitations

* ~~No last-connection timestamp in the contract~~ — shown since WEB Prompt 32.
* No other technicians' live sessions: an `admin` sees *CON OTRO TÉCNICO* from
  the request, not a session.
* The detail's history lists `CLOSED` sessions only; the live one is the status
  block. The general history still offers `CONNECTING` / `ACTIVE`.
* No deep link: the detail has no URL.

### Files

```text
app/console/device_detail/device_detail_cubit.dart (+ state)
app/console/device_detail/widgets/device_detail_view.dart
app/console/device_board/widgets/device_assistance_widgets.dart  shared with the board
app/console/live_assistance_notice.dart                          shared with the history
features/remote_session_history/presentation/widgets/device_history_section.dart
test/app/console/device_detail_widget_test.dart
test/app/console/device_detail/device_detail_cubit_test.dart
```

### Validation in Chrome (WEB Prompt 31, 2026-12-09)

Isolated environment, nothing shared touched (no Neon, no backend on `:3000`, no
tablet, no WebRTC). `remote_control_backend` `main` `e2d356e` exported with
`git archive`, its own `node_modules`, `node dist/main` on `127.0.0.1:3200`
over a new disposable embedded PostgreSQL 17.12 (`127.0.0.1:55432`). This branch
by `flutter run -d web-server` on `localhost:5173`. Temporary admin and two
temporary technicians, four devices (three enrolled with `/devices` sockets from
a Node script, one created without any data). 31 closed sessions produced only
through the contract (request → assign → accept → create → activate or not →
close by technician or by device), then a 32nd during G.

| | Scenario | Seen |
|---|---|---|
| A | online device | header, *Online*, *no autoriza el control remoto*, *Sin solicitud*, all data; `updatedAt` labelled as record change, *Última conexión: No disponible* |
| B | offline device | *Offline*, no action, its 2 interventions readable |
| C | request from the detail | TOMAR SOLICITUD → ESPERANDO AL USUARIO; device accepts → AUTORIZADA (realtime) → INICIAR ASISTENCIA → CONECTANDO + VER ASISTENCIA |
| D | paged history | `page=1&limit=20&status=CLOSED&deviceId=<uuid>` → `1–20 de 25`; SIGUIENTE → `page=2…` → `21–25 de 25 · Página 2 de 2` |
| E | technician | 25 own rows of 29 on the device; no `technicianId` |
| F | admin | 29 rows, both technicians, one request without `technicianId`; VER HISTORIAL COMPLETO → general history with the device chip, one request with the same `deviceId` |
| G | realtime | with the detail of another device open: presence Online → Offline when its socket closed; on the device of the `CONNECTING` session, a device close → no live state, the history re-read by itself with the new row (*No llegó a conectarse*, *Dispositivo*) |
| H | navigation | PANEL → detail → VER DETALLE (no network request) → CERRAR → detail → VOLVER AL PANEL; HISTORIAL → PANEL returns to the detail with its scroll and **no** request |
| I | responsive | 1920 px two columns with table; 420 px (same-origin iframe, the window being maximized): stacked, cards, wrapped pagination, no overflow |

Unnamed device: *Sin nombre asignado* and *No informado/a* for every missing
field. No application error in the console (only the dev server's `dwds` debug
client reconnect notices); no token, password, SDP or ICE in any log. Final
state: 32 `CLOSED`, 0 `ACTIVE`, 0 `CONNECTING`; every temporary process stopped
and the isolated backend, database and scripts deleted.

## Presence timestamps (WEB Prompt 32)

### Contract

BACKEND Prompt 40 added two fields to every device object of `POST /devices`,
`GET /devices`, `GET /devices/:id` and `PATCH /devices/:id` — see
[ENDPOINTS.md → Presence timestamps](backend/ENDPOINTS.md#presence-timestamps):

| Field | Type | Meaning |
|---|---|---|
| `lastConnectedAt` | ISO 8601 UTC or `null` | last authenticated `/devices` socket the backend **accepted**. A second simultaneous socket moves it too, so it is not "connected since" |
| `lastDisconnectedAt` | ISO 8601 UTC or `null` | instant the backend **detected** that the device's last socket went away (`ONLINE -> OFFLINE`). Detection, not the drop |

Both are persisted, survive a backend restart and only move forward. Clients
cannot write them. The device block embedded in support requests and remote
sessions does not carry them, and the console does not need it to.

### Model

* `Device.lastConnectedAt` / `Device.lastDisconnectedAt` (`DateTime?`, UTC as
  sent). `DeviceDto` reads them like `createdAt`: absent, `null` or unreadable
  is `null`, never an error, so the device list survives a backend that does
  not send them.
* They are part of `Device`'s equality: a refresh that only moves a date
  rebuilds the board and the detail.
* `updatedAt` keeps its meaning (last change of the record) and is never used
  as a connection time.
* **Presence is still `isOnline` only.** Nothing compares the dates to decide
  ONLINE / OFFLINE, and nothing enables or disables an action from them
  (`DeviceBoardEntry.canTakeRequest` reads `isOnline`, as before).

### How they are read

`DevicePresenceRecord.of(device)` (`app/console/device_board/device_presence_timestamps.dart`)
follows the contract's table, with `isOnline` first:

| `isOnline` | Dates | Record | Row (panel) |
|---|---|---|---|
| `true` | any | `online` | *Última conexión: 10/12/2026 09:35* (or *No disponible*) |
| `false` | both `null` | `none` | *Última conexión: No disponible* |
| `false` | `lastDisconnectedAt >= lastConnectedAt`, or only the disconnection | `offlineEndRecorded` | *Última desconexión detectada: 10/12/2026 10:02* |
| `false` | `lastDisconnectedAt` `null` or older than `lastConnectedAt` | `offlineEndNotRecorded` | *Última conexión: 10/12/2026 09:35 · desconexión no registrada* |

`none` is worded "no records", never "never connected": devices created before
BACKEND Prompt 40 start with `null` even if they connected earlier.

### Display

* **Format:** `dd/MM/yyyy HH:mm`, e.g. `10/12/2026 09:35`, on the browser's
  local clock. `presenceTimestampLabel` uses the console's `LocalCalendar`
  (`SystemLocalCalendar` = `DateTime.toLocal()` in production, a pinned zone in
  tests) and the very formatter of *Registrado* and *Última modificación*
  (`historyDateTimeLabel`), so the board and the detail cannot format a date
  differently. The raw ISO string is never shown. Missing: *No disponible*.
* **No relative time** ("hace 5 minutos"): a fixed date needs no timer.
* **Board row:** one secondary line under the public id (history icon, small,
  muted, at most two lines). Online rows show the last connection, offline rows
  the detected disconnection; its tooltip gives both dates. Name, public id,
  presence, assistance and action keep their place; the row grows by one short
  line. The line is also part of the row's semantics label. Dates are not a
  search field and do not affect the filters.
* **Detail:** *DATOS DEL DISPOSITIVO* shows *Última conexión* and *Última
  desconexión detectada* (between *Registrado* and *Última modificación del
  registro*), each with a note. *ESTADO ACTUAL* keeps the presence as its own
  element. While online, an earlier disconnection stays visible and is noted
  *Desconexión anterior: el dispositivo está conectado ahora*; an offline
  disconnection is noted as the detection time; after a crash an older
  disconnection is noted *Anterior a la última conexión…*. When the detail
  shows a device that is no longer current (it left the list, or the list could
  not be read), the notes say nothing about "now".

### Realtime

Unchanged flow, nothing added:

```text
backend: presence change ─► device:presence-updated {deviceId}
web:     coordinator ─► DevicesRefreshRequested ─► GET /devices (coalesced, in order)
         DeviceDto (with the dates) ─► DevicesBloc ─► DeviceBoardCubit ─► board
                                                                       └► DeviceDetailCubit ─► detail
```

The backend answers that GET with the timestamp of the transition it announced.
A second simultaneous socket moves `lastConnectedAt` without any event; the
console shows it at its next reload (see [REALTIME.md](REALTIME.md#presence-timestamps-web-prompt-32)).

### Limitations

* `lastDisconnectedAt` is when the backend **noticed**: a silent network loss is
  detected by the heartbeat, up to `pingInterval + pingTimeout` later.
* If the backend process ends without closing its sockets (crash, `kill`, or a
  signal: the production entry point has no shutdown hooks), no
  `lastDisconnectedAt` is written for the devices that were connected; the row
  then says *desconexión no registrada*. Only an orderly `app.close()` records
  them. The client never invents a time.
* A second socket's `lastConnectedAt` waits for the next reload (no event).
* No "last seen" while online, and no reason for a disconnection (network,
  deactivation, re-enrollment): the backend stores neither.
* Minutes on screen: two transitions in the same minute read the same.
* Single backend instance assumed, as for `isOnline`.

### Compatibility

A backend without BACKEND Prompt 40 omits both fields: every device reads
*No disponible* in the row and the detail, and presence, filters, search and
actions are exactly as before. Checked against the real previous backend
(`e2d356e`) in Chrome.

### Files

```text
features/devices/domain/entities/device.dart              two fields, in props
features/devices/data/models/device_dto.dart              optional parsing
app/console/device_board/device_presence_timestamps.dart  record, labels, notes, formatter
app/console/device_board/widgets/device_board_tile.dart   secondary line + tooltip
app/console/device_board/widgets/device_board_section.dart  LocalCalendar to the rows
app/console/device_detail/widgets/device_detail_view.dart   two fields with notes
app/console/dashboard_page.dart                           passes the calendar
```

### Tests

| File | Tests | Covers |
|---|---|---|
| `test/features/devices/data/devices_contract_test.dart` | +7 | documented bodies with both dates (verbatim), `null`s of `POST /devices`, absent fields (old contract), one field only, unreadable values, equality on a date change, `GET /devices/:id` |
| `test/app/console/device_board/device_presence_timestamps_test.dart` | 22 | format, UTC → local (day change, +05:30, DST, system zone), *No disponible*, shared formatter, records, summaries and notes, a tablet through first connection / disconnection / reconnection / second socket / old socket closed / crash / orderly stop, no authority from dates |
| `test/app/console/device_presence_timestamps_widget_test.dart` | 18 | whole console: never connected, online, offline, crash, old contract, `device:presence-updated` (one GET per event, history not re-read), second socket without event or polling, late answer, temporary REST error, quick switch between details, device leaving the list, 1920 / 1000 / 420 px, actions, filters, search, history, no extra REST (`GET /devices/:id` never called, 30 s idle without requests) |
| `test/app/console/device_detail_widget_test.dart` | changed | test 5 reads the two new fields instead of the provisional one |

`flutter test`: 2347 passed. The tests of WEB Prompts 23–31 are unchanged and
pass.

### Validation in Chrome (WEB Prompt 32, 2026-12-11)

Isolated environment, nothing shared touched (no Neon, nothing on `:3000`, no
tablet). `remote_control_backend` `main` `a7f164b` exported with `git archive`,
its own `npm ci`, on `127.0.0.1:3200` (heartbeat 5 s / 5 s), over a new
disposable embedded PostgreSQL 17.12 on `127.0.0.1:55433`. This branch built
with `--dart-define=BACKEND_BASE_URL=http://127.0.0.1:3200`, served on
`127.0.0.1:5173`. A temporary admin; three devices (one created empty, two
enrolled) driven by real Socket.IO clients on `/devices`. Requests counted with
the browser's Resource Timing API.

| | Scenario | Seen |
|---|---|---|
| A | never connected | row *Última conexión: No disponible*; detail both *No disponible*, "ninguna conexión / desconexión" |
| B | first connection | with the detail open, without reload: *Online*, *Última conexión 11/12/2026 19:54* (22:54:47Z), disconnection *No disponible*; one `GET /devices` + one `GET /support-requests`, history not re-read |
| C | disconnection | *Offline*, *Última desconexión detectada 11/12/2026 19:54* with the detection note; one GET pair |
| D | reconnection | row *Online*, *Última conexión: 11/12/2026 19:56*; tooltip keeps the disconnection of 19:54 |
| E | two sockets | second socket, then the first one closed: REST kept `lastDisconnectedAt` unchanged and the device ONLINE; the console made **no** request and kept 19:56; ACTUALIZAR (one `GET /devices`) → 19:57. Closing the last socket → *Última desconexión detectada 19:57* |
| F | restarts | backend killed with a device connected: after restart the dates of the other device persisted, that device read *Offline · Última conexión 19:58 · desconexión no registrada*, detail *No quedó registrado cuándo terminó…*. Reconnected, then orderly `app.close()` (a harness calling it; the production entry point has no shutdown hook) and restart: *Última desconexión detectada 19:59* recorded and persisted |
| G | board and detail | same dates in both for every device and step |
| H | responsive | 1920 px window: one line per row, two-column detail. 420 px (same-origin iframe, the window being maximized): the line wraps to two lines, the detail stacks, no overflow |
| I | old contract | the previous backend `e2d356e` on its own disposable database: `GET /devices` without either field; rows and detail *No disponible*, presence Online → Offline in realtime as before |

No application error in the console and no token, password, SDP or ICE in it.
Final state: every temporary process stopped (backends, simulators, static
server, PostgreSQL via `pg_ctl`), the isolated backend, databases and scripts
deleted.

## Android diagnostics (WEB Prompt 33)

The console **reads and shows** the last basic diagnostics each tablet
published. It never publishes, requests or edits them: only the Android app,
authenticated with its own Device JWT, writes them (`POST /device/diagnostics`,
DEVICE Prompt 48).

### Contract

BACKEND Prompt 41 added `diagnostics` to every device object of `POST /devices`,
`GET /devices`, `GET /devices/:id` and `PATCH /devices/:id` — see
[ENDPOINTS.md → Device diagnostics](backend/ENDPOINTS.md#device-diagnostics)
(copied verbatim from `remote_control_backend` `main` `08c3824`):

```json
"diagnostics": {
  "appVersion": "1.4.0",
  "appBuildNumber": "42",
  "batteryLevel": 78,
  "isCharging": true,
  "reportedAt": "2026-12-11T13:45:00.000Z"
}
```

| Field | Type | Origin | Meaning |
|---|---|---|---|
| `diagnostics` | object or `null` | backend | `null`: the backend never accepted a publication of this tablet |
| `appVersion` | string or `null` | Android `versionName` | version of the installed app |
| `appBuildNumber` | string or `null` | Android `versionCode`, as text | build of the installed app |
| `batteryLevel` | integer 0–100 or `null` | Android | battery percentage |
| `isCharging` | boolean or `null` | Android | `true` = CHARGING |
| `reportedAt` | ISO 8601 UTC | **backend clock** | when the backend received and accepted the last publication |

Inside the object `null` means "never reported". Each field is the last value
received **for that field**, not necessarily from the same publication. The
device object embedded in support requests and remote sessions does not carry
it. There is **no realtime event** for it (see below).

### Model and parsing

* `DeviceDiagnostics` (`features/devices/domain/entities/device_diagnostics.dart`)
  with the five nullable fields; `Device.diagnostics` is optional and part of
  `Device`'s equality, so a refresh where only the diagnostics changed rebuilds
  `DevicesBloc`, the board and the detail.
* `DeviceDiagnosticsDto` (data layer) reads every field on its own and never
  fails the device or the list:

| Input | Result |
|---|---|
| property absent (older backend), `null`, or not a JSON object | `diagnostics: null` |
| `{}` or an object with nothing readable | an empty `DeviceDiagnostics` (every field unavailable, no row line) |
| `batteryLevel` not an integer 0–100 (`"78"`, `78.5`, `-1`, `101`, `true`) | `null`; never clamped, never `0`. `78.0` reads as 78 (JSON numbers are doubles in the browser) |
| `isCharging` not a JSON boolean (`"true"`, `1`, `0`) | `null`; never `false` |
| `appVersion` empty, longer than 64, or with control/format/line-separator characters (bidi overrides, zero-width) | `null` |
| `appBuildNumber` not a 1–32 string of `0-9 A-Z a-z . _ + -` (a JSON number included) | `null` |
| `reportedAt` missing or unreadable | `null`, the readings are kept and shown without a date |

### Display

All the wording, thresholds and classification live in one file,
`app/console/device_board/device_diagnostics_presentation.dart`, shared by the
row and the detail. Every threshold is **presentation only**.

**Installed version.** `diagnostics.appVersion` (+ build) is shown as the
installed version: *1.4.8 (48)*. The top-level `appVersion` is shown apart as
*Versión registrada* (declared at activation or edited by a technician, not
verified by the tablet). It is never used in place of an unreported version.
When both exist and differ, the detail says so — *Versión registrada: 1.0.0. La
diferencia puede deberse a una actualización posterior al registro y no indica
por sí sola un error* — and when they match, *Coincide con la versión
registrada*. Strings are compared as they are; nothing is parsed as SemVer.

**Battery.** *78 %* (non-breaking space), *No disponible* when unknown. The icon
fills in proportion to the level (0–6 bars) and is coloured by band; the band is
also in words in the detail and in the row's semantics:

| Level | Band | Colour |
|---|---|---|
| 0–20 % | *Batería baja* | error |
| 21–50 % | *Batería intermedia* | amber |
| 51–100 % | *Batería suficiente* | green |

The percentage is always text, so nothing depends on colour alone. No
animation.

**Charging.** `true` → *Cargando*; `false` → *No está cargando*, with the note
that the tablet may still be plugged in (Android reports FULL or NOT_CHARGING
then); `null` → *No disponible*. "Sin cargador" is never shown.

**Age of the report** (`DiagnosticsFreshness`), measured against the browser's
clock when the view is built:

| `reportedAt` | Detail | Row |
|---|---|---|
| up to 15 min old | *Reciente* | nothing |
| more than 15 min | *Diagnóstico posiblemente desactualizado* | *Posiblemente desactualizado* |
| more than 24 h | *Diagnóstico antiguo* | *Diagnóstico antiguo* |
| later than the browser's clock by more than 1 min | *Antigüedad desconocida* (clocks disagree) | *Antigüedad desconocida* |
| missing | *Antigüedad desconocida* | *Antigüedad desconocida* |

A future instant never produces a negative age; up to 1 minute ahead is read as
"just now" (server and browser clocks never agree to the second). The date
itself is `dd/MM/yyyy HH:mm` on the browser's clock, with the formatter of every
other date of the detail (`historyDateTimeLabel` through the console's
`LocalCalendar`). **The age is computed when the data arrives or the view is
rebuilt, not continuously**: no timer exists, so with the screen left open a
*Reciente* stays until the next rebuild (a refresh, a presence event, going
back to the board). The detail says so under *Reciente*.

**Board row.** One small, muted line with only the known values: battery
(icon + percentage), charging state, *App 1.4.8 (48)*, and the age warning when
there is one. Its tooltip lists every value and the report date; it is part of
the row's semantics label. Placement:

* wide row: under the presence, in the status column, so the row does not grow;
* narrow row (< 620 px): last, after the action — name and id, presence,
  action, then diagnostics; beside the detail button when there is no action,
  so the row does not grow either. It wraps instead of overflowing.

A tablet without diagnostics (or with nothing readable) gets no line at all.
Diagnostics are not a search field and do not affect the filters.

**Detail.** A *DIAGNÓSTICO ANDROID* section between *ESTADO ACTUAL* and *DATOS
DEL DISPOSITIVO*: *Versión instalada* (with the comparison note), *Número de
compilación*, *Batería*, *Estado de carga*, *Último diagnóstico* (*Momento en que
el servidor recibió el último diagnóstico. No indica que la tablet esté
conectada ahora*), *Antigüedad*, and the refresh hint. Presence, last
connection, last disconnection and diagnostics stay separate elements. While
the device is offline the date adds *La tablet está desconectada: son los
últimos valores que publicó*; when it left the list (WEB Prompt 31), the last
diagnostics seen are kept as *Últimos datos conocidos* and no action is
offered. Without diagnostics the section shows one informative state — *El
servidor no tiene ningún diagnóstico de esta tablet*, with the note that older
app versions do not publish them — and invents no value. Values are selectable
for copying; nothing is editable.

### Updates

```text
tablet: POST /device/diagnostics ─► backend stores it ─► (no event)
web:    first load / ACTUALIZAR / device:presence-updated / socket reconnection
        ─► GET /devices (coalesced, in order) ─► DeviceDto + DeviceDiagnosticsDto
        ─► DevicesBloc ─► DeviceBoardCubit ─► board
                                         └► DeviceDetailCubit ─► detail
```

* **ACTUALIZAR** — the board's, or the app bar's, which is also the detail's —
  is the manual way to see a new report: one `GET /devices`. The detail has no
  button or request of its own. **It reads the last diagnostics stored by the
  backend; it does not make the tablet measure or send a new one.** The detail
  says so in a one-line hint.
* A failed or timed-out refresh keeps the previous diagnostics with the existing
  *No se pudo actualizar; se muestran los últimos datos recibidos* banner.
* The ordering of `DevicesBloc` (one GET in flight, coalesced, applied in
  order) also protects the diagnostics: an older answer cannot overwrite a
  newer one.
* No polling, no timer, no new Socket.IO listener (asserted by a test of the
  realtime client), no `GET /devices/:id`.

### Android execution limits

DEVICE Prompt 48 publishes after the tablet is READY, groups battery changes and
keeps at least 60 s between publications, and nothing guarantees it runs when
Android stops or freezes the app. So an old report is not proof of a fault, and
a recent one is not proof of presence: `isOnline` is the only presence.

### Compatibility

* A backend without BACKEND Prompt 41 omits `diagnostics`: rows have no
  diagnostics line, the detail shows the informative state, and presence,
  filters, search and actions are exactly as before (checked in Chrome against
  `a7f164b`).
* An app older than DEVICE Prompt 48 never publishes: `diagnostics: null`, same
  informative state.
* A partial publication shows only the received values.

### Security

Diagnostics are descriptive. No action is enabled, disabled or hidden by a
battery level, a charging state, an installed version or a recent report:
`DeviceBoardEntry.action` and `canTakeRequest` read `isOnline` and the support
request only. The web never edits diagnostics (no field, no request), sends no
new credential, and the object carries no token or secret.

### Files

```text
features/devices/domain/entities/device_diagnostics.dart     domain model
features/devices/domain/entities/device.dart                 optional field, in props
features/devices/data/models/device_diagnostics_dto.dart     tolerant parsing
features/devices/data/models/device_dto.dart                 reads diagnostics
app/console/device_board/device_diagnostics_presentation.dart labels, bands, age, version
app/console/device_board/widgets/device_diagnostics_widgets.dart battery icon, row line
app/console/device_board/widgets/device_board_tile.dart      placement + semantics
app/console/device_board/widgets/device_board_section.dart   build-time clock to the rows
app/console/device_detail/widgets/device_detail_view.dart    DIAGNÓSTICO ANDROID, Versión registrada
docs/backend/ENDPOINTS.md, docs/backend/REALTIME.md           synced from the backend
```

### Tests

| File | Tests | Covers |
|---|---|---|
| `test/features/devices/data/devices_contract_test.dart` | +17 | documented bodies (verbatim), `null`, absent, partial, battery 0 / 100 / absent / invalid / `78.0`, `isCharging` true / false / null / non-boolean, version and build, non-SemVer, malformed text (bidi, zero-width, newline, too long, numbers), `reportedAt` missing or unreadable, non-object, empty object, equality on a diagnostics-only change, `GET /devices/:id` |
| `test/features/devices/presentation/devices_bloc_test.dart` | +1 | a refresh where only diagnostics changed reaches the state |
| `test/app/console/device_board/device_diagnostics_presentation_test.dart` | 25 | labels, band edges, bars, charging wording, version label and comparison, notes, every age threshold, future and missing dates, zones, local time, row line, tooltip, semantics, no authority from diagnostics |
| `test/app/console/device_diagnostics_widget_test.dart` | 34 | whole console: ONLINE / OFFLINE with and without diagnostics, declared vs reported version, ages, partial and empty records, ACTUALIZAR (board and app bar), presence event, quick switch, late answer, network error and timeout, no extra request or polling, actions with any diagnostics, history navigation, search, filters, 1920 / 1000 / 420 px, row height, narrow placement, semantics, read-only, older backend |
| `test/features/technician_realtime/data/technician_realtime_client_test.dart` | +1 | the events listened to are exactly the previous ones |

`flutter test`: 2425 passed. The tests of WEB Prompts 23–32 are unchanged and
pass (only the contract fixtures copied from `ENDPOINTS.md` gained the
documented `diagnostics` lines).

### Validation in Chrome (WEB Prompt 33, 2026-12-14)

Isolated environment, nothing shared touched (no Neon, nothing on `:3000`, no
tablet, DEVICE not modified). `remote_control_backend` `main` `08c3824`
exported with `git archive`, its own `npm ci`, on `127.0.0.1:3200` (heartbeat
5 s / 5 s), over a new disposable embedded PostgreSQL 17.12 on
`127.0.0.1:55433`, random JWT secrets and a temporary admin. This branch built
with `--dart-define=BACKEND_BASE_URL=http://127.0.0.1:3200`, served on
`127.0.0.1:5173`. Seven simulated tablets created, enrolled and authenticated
through the real contracts (`POST /devices`, `/enrollment`,
`/device-enrollment/activate`, `/device-auth/login`, Socket.IO `/devices`) and
publishing with `POST /device/diagnostics`. Every value on screen was checked
against `GET /devices`. Requests counted with the Resource Timing API.

`reportedAt` is stamped by the backend clock and cannot be sent, so the dates of
the *old*, *possibly outdated* and *future* cases were shifted directly in the
disposable database (−30 h, −40 min, +3 h); the values still reached the
console through `GET /devices`.

| | Scenario | Seen |
|---|---|---|
| A | no diagnostics | no row line, rows as before; detail *El servidor no tiene ningún diagnóstico de esta tablet*, no battery or charging invented, *Versión registrada 1.0.0* noted as not verified |
| B | first report | published `1.4.8 / 48 / 78 / true`: no request and no change for 5 s (no event); ACTUALIZAR → exactly one `GET /devices`, row *78 % · Cargando · App 1.4.8 (48)* under *Online*, same row height; tooltip *Último diagnóstico: 14/12/2026 10:54* (13:54:01Z in UTC−3) |
| C | battery change | detail open, published `64 / false`: unchanged until the app bar's ACTUALIZAR (one `GET /devices` + one `GET /support-requests`, history not re-read) → *64 % · Batería suficiente*, *No está cargando* with its note |
| D | versions | declared `1.0.0`, reported `1.4.8 (48)`: both shown, difference not called an error; a later `2.0.0 (200)` against `1.4.8` too; equal versions → *Coincide con la versión registrada* |
| E | old report | −30 h: row *12 %* (red, 1 bar) *Diagnóstico antiguo*; detail *13/12/2026 04:55*, *Diagnóstico antiguo* and its note. −40 min: *Posiblemente desactualizado*. +3 h: *Antigüedad desconocida* with the clocks note |
| F | offline | socket closed: the presence event made one `GET /devices` + one `GET /support-requests`; row *Offline* keeping *91 % · Cargando*; detail *La tablet está desconectada: son los últimos valores que publicó* |
| G | partial | only `batteryLevel: 35`: row *35 %* alone; detail *No disponible* for version, build and charging |
| H | failed refresh | backend stopped, ACTUALIZAR: *No se pudo actualizar; se muestran los últimos datos recibidos. No se pudo conectar con el servidor*, diagnostics kept, still signed in; backend restarted: the reconnection refreshed, banner gone, diagnostics persisted |
| I | navigation | PANEL → FICHA → VER HISTORIAL COMPLETO → PANEL: detail as left; back to the board with the same scroll, state and actions |
| J | responsive | 1920 px window: line under the presence. 420 px (same-origin iframe, the window being maximized): name, presence, action, then diagnostics; no overflow; the detail stacks. A row without action grew one line, fixed in this branch (diagnostics beside the detail button) and re-checked |
| K | older backend | `a7f164b` on its own disposable database: `GET /devices` without `diagnostics`, `POST /device/diagnostics` → 404; no row line, informative detail, presence Online → Offline in realtime as before |
| L | security | WAITING requests on a 12 % / old tablet and a 100 % one: TOMAR SOLICITUD enabled on both, disabled on an offline 91 % one; after publishing 100 % / `2.0.0` and 5 %, the same; TOMAR on the first one worked (*ESPERANDO AL USUARIO*). A publication on the tablet whose stored date was in the future answered `applied: false` and the console kept showing what REST had |

Opening a detail made no device request (only the read of its history, as since
WEB Prompt 31). No application error in the console (only
browser-extension messages) and no token, password, SDP or ICE in it. Final
state: every temporary process stopped (backends, simulator, static server,
PostgreSQL via `pg_ctl`), the isolated backends, databases, secrets and scripts
deleted.

## Narrow rows: the action on one line (WEB Prompt 34)

Below 620 px a row stacks identity, presence and then the action beside the
VER FICHA chevron. The action used to share that line with a spacer, both
flexible, so it got half of the free width: at 420 px **TOMAR SOLICITUD**
broke into three lines in Chrome (*TOMAR / SOLICITU / D*), and INICIAR
ASISTENCIA and VER ASISTENCIA did the same in widget tests (4 to 8 lines,
and a 35 px overflow at 320 px).

The action now takes the whole free line, aligned left; only on a line too
short even for that does it shrink (`FittedBox`, scale down) instead of
wrapping. It is the same button with the same key and the same handler: the
assignment, the start of an assistance and VER ASISTENCIA are unchanged, and
none of them depends on the width. A row without an action is unchanged too.

Checked in Chrome at 420 px (same-origin iframe) with a real `WAITING` request
of the T10A: one line, drawn at its own size; at 1568 px the wide row is as
before. Regression tests in `device_board_widget_test.dart`, group
*P34. narrow row actions stay on one line* (420, 400 and 360 px; INICIAR and
VER ASISTENCIA at 420 px). The validation of WEB Prompt 34 is in
[INTEGRATED_E2E_VALIDATION.md](INTEGRATED_E2E_VALIDATION.md).

## Validation in Chrome (2026-12-09)

Isolated environment. Neither Neon nor the shared backend on `:3000` was
touched, and no tablet was used.

**Setup**

* `remote_control_backend` `main` `7eb1c9d`, exported with `git archive` and
  run as `node dist/main` on `127.0.0.1:3200`.
* A new, disposable embedded PostgreSQL on `:54329`.
* Random JWT secrets and a temporary admin created with `bootstrap:admin`.
* `REMOTE_SESSION_CONNECTING_TTL_MS=30000`, so that a SYSTEM close could be
  observed.
* Six simulated tablets, driven only by documented endpoints and events.
* This branch built with
  `--dart-define=BACKEND_BASE_URL=http://127.0.0.1:3200` and served on
  `localhost:5173`.

**Seen**

* 6 devices: 3 connected, 3 disconnected, one of them never enrolled. Tiles and
  chips matched.
* A tablet came online and another asked for help. Without ACTUALIZAR: 4/2, the
  row showed SOLICITA ASISTENCIA, and *Solicitudes pendientes* went to 1.
* Search `sky`, then *Desconectados*, then *En asistencia*: *Mostrando 1 de 6*,
  then the no-match state. LIMPIAR FILTROS emptied the box as well.
* TOMAR SOLICITUD from the row: ESPERANDO AL USUARIO.
* The tablet accepted: AUTORIZADA and INICIAR ASISTENCIA, through
  `support-request:updated`.
* INICIAR from the row: CONECTANDO, *En asistencia (1)*, tile at 1. VER
  ASISTENCIA scrolled to the assistance.
* After the TTL, the backend closed the session as `SYSTEM`. The row was no
  longer controllable, the tile went back to 0 and the request moved to the
  history.
* A second assistance, on a device found by `780 724`, was closed with
  FINALIZAR: *Asistencia finalizada*, closed by the technician, nothing
  controllable.
* A third assistance was revoked with `PATCH /devices/:id {isActive:false}`.
  The SYSTEM close and the presence event arrived together. The row went
  Offline with the disabled icon, the tiles to 3/3 and 0, without a reload.
* At about 760 px and 400 px, measured through a same-origin iframe because the
  window was maximised: the summary went to 2×2 and then 1 column, the app bar
  showed icons only, the rows stacked, nothing overflowed.
* No console errors.
* 20 s of inactivity made no request. A presence change made exactly one
  `/devices` read and one `/support-requests` read.

**Not validated**

* A real `ACTIVE` session (WebRTC with a tablet). The EN ASISTENCIA state is
  covered by the automated tests only.
