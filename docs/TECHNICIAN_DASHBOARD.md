# Technician dashboard — device board and activity summary

WEB Prompt 29. How the main screen of the technician console is organised,
where every figure comes from, and what the backend does not (yet) let it show.

The contracts are [backend/ENDPOINTS.md](backend/ENDPOINTS.md) and
[backend/REALTIME.md](backend/REALTIME.md). Realtime handling is in
[REALTIME.md](REALTIME.md); the assistance itself in
[SESSION_LIFECYCLE.md](SESSION_LIFECYCLE.md).

## Layout

```text
┌ App bar ─ REMOTE CONTROL [PANEL|HISTORIAL] · ACTUALIZAR · user · SALIR ─┐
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

Inside the panel, all of it happens on one page, by scrolling.

| Control | Effect |
|---|---|
| Tile *Dispositivos conectados* / *desconectados* | selects that filter and scrolls to the board |
| Tile *Solicitudes pendientes* | scrolls to the request queue |
| Tile *Tus asistencias activas* | with a live session it scrolls to the assistance; without one it selects *En asistencia* |
| Row button **VER ASISTENCIA** | scrolls to the open assistance |

## Data available

| Need | Source | Notes |
|---|---|---|
| Devices, name, id, model, manufacturer, Android | `GET /devices` | whole list, newest first, **not paginated**, no query parameters |
| ONLINE / OFFLINE | `Device.isOnline` of `GET /devices` | backend presence, computed per request |
| Disabled device | `Device.isActive` | shown with a block icon |
| Request per device | `GET /support-requests` (whole list) | active = `WAITING`, `ASSIGNED`, `ACCEPTED`. At most one per device |
| Own live session | `GET /remote-sessions/current` | only the session of the signed-in technician |
| Last connection | — | **not provided by the backend**, so it is not shown |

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

* Search matches name, `publicId`, model and manufacturer. It ignores case and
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

1. **Last connection.** No `lastSeenAt` or similar field exists, so it is not
   shown. `updatedAt` is not a last connection.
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
