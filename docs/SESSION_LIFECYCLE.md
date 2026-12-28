# Remote session lifecycle on the technician console — decisions

How `remote_control_web` keeps a `RemoteSession` honest when the `/technicians`
socket, the backend or the peer connection let it down. The contract — the
automatic `SYSTEM` close, the 60 s grace period, the 120 s `CONNECTING` TTL —
is [docs/backend/REALTIME.md](backend/REALTIME.md#remote-session-lifecycle-automatic-close)
and [docs/backend/ENDPOINTS.md](backend/ENDPOINTS.md), copied from
`remote_control_backend`; it is not repeated here.

## PostgreSQL is the authority

The console never infers that it may control a tablet from what it still holds:

```text
RemoteSessionBloc still shows ACTIVE    -> not enough
RTCPeerConnection still connected       -> not enough
the control data channel is still open  -> not enough
```

Remote control is available only while **all** of this holds
(`TechnicianConsoleCoordinator._publishControlAuthority`):

```text
signed in
+ RemoteSession ACTIVE and no close in flight
+ its last GET /remote-sessions/current succeeded        (isVerified)
+ a read started after the socket last came back answered (authority check)
+ the /technicians socket is connected
```

The socket is part of it because it is how the console hears
`remote-session:closed`. Without it the backend may close the session — on its
own, after the grace period — and the console would not know. The peer
connection says the tablet can be *reached*; it never says the technician may
reach it.

The tablet applies the same rule on its side: it suspends commands as soon as it
loses its own socket, and stops everything after 45 s without authority.

## Suspension

The moment any condition above stops holding, the coordinator tells the WebRTC
BLoC that no session is authorised. That happens synchronously, in the listener
that noticed the change — before any REST call is even sent:

```text
a finger still down        -> lifted: one touch_cancel, best effort, if the
                              channel is still open (it ends a gesture, it
                              does not start one); the tablet's watchdog lifts
                              it anyway
pending commands           -> dropped, not answered, not resent
settle guard, last command -> forgotten
new commands               -> refused at the BLoC, not queued
```

Nothing is held for later: when the authority comes back, no command issued
during the suspension goes out. The peer connection and the data channel are
**kept** — a socket that blinked is not a reason to tear a working video down.

## Reconnection

```text
socket drops
  remote control suspended (above)
  signaling room forgotten
socket reconnects (a new connection id)
  authority check = n          required before the request leaves
  GET /remote-sessions/current
  GET /devices, GET /support-requests
  remote-session:join again    (keeps the session alive within the grace)
GET answers
  null / CLOSED           -> assistance ends: peer connection, data channel,
                             candidate queues, room; the queue is re-read
  same session, live      -> check n answered: remote control comes back; the
                             existing peer connection is kept, no new offer
  another live session    -> the old peer connection is released, nothing is
                             inherited; the new one is joined and negotiated
                             like any other
  failure                 -> session kept on screen, *unverified*: remote
                             control stays suspended, the peer connection is
                             kept, REINTENTAR is offered
```

A read that was already in flight when the socket came back **cannot** answer
the check: it is marked stale, its answer dropped, and the read made again.
There is no polling: if REST stays unreachable, the console waits for the user,
the next reconnection or the next trigger.

The join is repeated on every reconnection because the backend counts a side as
*taking part* only while one of its sockets is joined; reconnecting alone does
not stop the grace period. A join refused `UNAUTHORIZED` — what a session closed
meanwhile looks like — triggers one more `GET /remote-sessions/current`.

## `remote-session:closed`

On `/technicians` it arrives when the tablet closed the session (`DEVICE`) or
the backend did (`SYSTEM`). Every value, known or not, means the same thing.

The backend emits it only after the close committed, and a closed session never
reopens. So for the session on screen it is acted upon at once, without waiting
for REST:

```text
remote control withdrawn (suspension, above)
peer connection, data channel, candidate queues released
signaling room forgotten
RemoteSession -> Idle
its id remembered as closed
then GET /remote-sessions/current
```

For any other id, nothing on screen changes: the id is remembered as closed (it
is) and REST is read. The id is never adopted as the current session.

## The history never touches the live session (WEB Prompt 30)

Opening **HISTORIAL** hides the panel without unmounting it: the
`RemoteSessionBloc`, the peer connection, the renderer and the coordinator keep
running, and nothing is closed, paused or re-read. The history only *reads*
`RemoteSessionBloc`'s settled states to know when the technician's own session
changed (`OwnSessionChangeTracker`), and re-reads
`GET /remote-sessions/history`; it never writes to the session, never calls
`GET /remote-sessions/:id` and offers no way to resume a closed session. See
[REMOTE_SESSION_HISTORY.md](REMOTE_SESSION_HISTORY.md).

## The user session ends (WEB Prompt 40)

Signing out, a `401`, a revocation, and now **another tab** of the same browser profile
signing out or signing in with another account, all end the assistance for this
console in the same way: the socket is closed, the peer connection and its data channel
are released, and nothing about it is sent. The login page says what happened to it —
except when the first sign of the end is the `401` of an ordinary read (the list of
devices, the queue): that one only says that the session is no longer valid.

It is not closed on the backend in the name of the new user, nor taken over by them:
the tab has no token of its own any more, and it does not use anybody else's. The
backend ends it when its grace period runs out. A FINALIZAR that was not confirmed
stays pending, and is asked for when that technician signs in again.

A renewed token is not the end of anything: the assistance does not notice. Neither is
losing the `admin` role while keeping `tecnico`: the assistance was the technician's.
See [SECURITY_TOKEN_STORAGE.md](SECURITY_TOKEN_STORAGE.md#one-token-many-tabs).

## A closed session stays closed

`RemoteSessionBloc` remembers every id the backend confirmed is over — a
successful `POST /remote-sessions/:id/close`, a `remote-session:closed`, or a
read that no longer returns it. Nothing brings one back:

```text
FINALIZAR -> Ending at once (not live) -> POST close ok -> Idle
          -> GET current fails            -> still Idle, no banner
          -> GET current 401              -> Idle, the user session ends

GET starts (backend: ACTIVE)
remote-session:closed                     -> Idle
GET answers ACTIVE                        -> dropped (stale), read again

close in flight, remote-session:closed    -> Idle
close then fails (network)                -> still Idle
```

A session FINALIZAR was pressed for is a stronger case: it is ended locally
before the backend says anything, and stays ended — see *FINALIZAR is final
locally* below. When both apply, *closed* wins: a read that still lists a session
already confirmed closed is an old read and resumes nothing.

Before this stage a `GET` failing right after a successful close re-emitted the
session it had "preserved", `ACTIVE` and no longer closing, and the console gave
remote control back.

## Presence in the header (B1)

**Defect.** During an assistance the header of *ASISTENCIA REMOTA* showed
`RemoteSession.device.isOnline`. That copy is only refreshed by
`GET /remote-sessions/current`, and `device:presence-updated` never reads it: the
event re-reads `GET /devices` and `GET /support-requests` (both carry presence),
not the session. A tablet that dropped and came back kept reading *Offline* in
the header while the device list next to it already said *Online*.

**Fix.** The header shows the presence of the session's device as the
`DevicesBloc` holds it (`isSessionDeviceOnline`, matched by `Device.id`, never by
`publicId`), and falls back to the session's own copy only while the list does
not contain the device (not loaded, failed, unknown device).

```text
device:presence-updated   -> GET /devices + GET /support-requests   (unchanged)
                             no extra request for the header
                             GET /remote-sessions/current NOT read
```

* **No redundant REST.** The header reuses the read the event already makes.
* **Old answers.** `DevicesBloc` serialises its reads: a `GET /devices` that left
  before a presence change is always followed by one that left after it, and
  answers are applied in the order they were asked. The last value shown is
  always the newest read.
* **Another device's event** re-reads the list (as before) and changes nothing in
  the header.
* **Presence is information only.** *Online* enables nothing: remote control is
  still decided by `ACTIVE` + a confirmed read + the socket
  (`_publishControlAuthority`). A tablet *Online* while control is paused stays
  paused.

## FINALIZAR is final locally (B2)

**Defect.** Pressing FINALIZAR kept the session live with `isClosing: true`
until `POST /remote-sessions/:id/close` answered. Remote control was suspended at
once, but the `RTCPeerConnection`, the `control` channel and the room were only
released by the answer — 1.9–2.7 s with Neon — and a network failure or a `5xx`
put the session back as `ACTIVE`, with remote control (`a close that failed
gives it back` was a test).

**Policy.** The technician decided. The decision is irreversible *for this
console* and never depends on REST:

```text
FINALIZAR
  1. the id is finalized (memory) and RemoteSessionEnding is emitted
     -> not live: the coordinator does what it does for any non-live session
        remote control withdrawn: a finger down gets touch_cancel (never a
          release), pending commands and the settle guard are dropped
        WebRTC generation bumped: late callbacks of the old negotiation die
        control channel and peer connection closed, candidate queues cleared
        signaling room forgotten, WebRTC recovery cancelled
  2. the id is written to PendingRemoteSessionCloseStore
  3. one turn of the event loop later: POST /remote-sessions/:id/close
```

The revocation is all local and runs before the request leaves (asserted by a
test that records the peer connection at the moment the close reaches the
repository). Nothing afterwards gives the session back: not a failed close, not
a `GET /remote-sessions/current` that still lists it (started before or after),
not an activation answered late, not an F5, not signing out and in again. The
FINALIZAR button disappears with the view, so there is no second press.

### What the backend said

`POST /remote-sessions/:id/close` is idempotent (`remote_control_backend`
Prompt 34, `f5b8a1c`): the first close **and** any repetition on a session of
this technician already `CLOSED` answer `200` with the session as it was
closed. The repetition writes nothing, emits nothing, and keeps the original
`endedBy` and `endedAt` — which may be `DEVICE` or `SYSTEM` when the tablet or
the backend closed it first. A late close never claims it. `404` is a session
that does not exist or is not this technician's (live or `CLOSED`, admin
included); `409` is now only a session still live whose support request cannot
be completed.

`CloseRemoteSession` returns a typed outcome:

| Answer | Outcome |
|---|---|
| `200`, same id, `CLOSED`, `endedAt` set — any `endedBy` | confirmed, no further read |
| `200` that does not describe that session as closed (another id, still live, no `endedAt`) | not trusted: `GET /remote-sessions/:id` decides (`CLOSED` → confirmed, live → unconfirmed and retried, another id → unconfirmed) |
| `404` (not found / not this technician's) | confirmed: nothing left to close |
| `409` → `GET /remote-sessions/:id` live | refused |
| `409` → `GET /remote-sessions/:id` `CLOSED` | confirmed (only a backend predating the idempotent close answers this way) |
| `409` → that read fails | unconfirmed |
| `403`, `400` | refused |
| no network, timeout, `5xx`, unreadable answer | unconfirmed |
| `401` | unconfirmed, reported: the user session ends |

`endedBy` is never required to be `TECHNICIAN`: the outcome carries the session
exactly as answered and the console logs its `endedBy`; *Asistencia
finalizada.* is shown whoever closed it.

The `409` path still reads by id rather than trusting the status alone. With
the current backend that costs one `GET` on a rare refusal; in exchange the
console stays correct against a backend that still answers `409` to a closed
session (compatibility). A valid `200` is not followed by any
`GET /remote-sessions/:id` — the contract says the response alone confirms
`CLOSED`. The `GET /remote-sessions/current` that follows any confirmation is
unchanged: it is about what comes next (a newer session, the queue), never
about bringing this one back.

`GET /remote-sessions/:id` is documented in `docs/backend/ENDPOINTS.md` and
returns closed sessions too. No contract was invented.

### Retries

Exactly the finalized id is ever sent, so a retry can never close a newer
assistance.

```text
unconfirmed      -> retry in 2 s, 5 s, 15 s, 30 s (five requests, ~1 min)
                    then "La asistencia se detuvo en esta consola, pero no se
                    pudo confirmar su cierre en el servidor." + REINTENTAR CIERRE
refused, 401     -> no automatic retry (same request, same answer)
socket reconnect -> one fresh schedule (the network came back)
REINTENTAR       -> one fresh schedule, one request per press
```

The close is confirmed — and the schedule stops, with no further request — by
any of: a confirmed outcome, `remote-session:closed` for that id (whoever won the
race), or a successful `GET /remote-sessions/current` that no longer lists it
(ownership scoped, one live session per technician). Then: *Asistencia
finalizada.*, the queue is re-read once, the store entry is removed.

While a close is pending no new assistance can be started (the backend may still
hold the old one). After confirmation everything is as usual.

### Persistence

Needed: without it an F5, a closed tab or a browser restart during an
unconfirmed close would read the session back from
`GET /remote-sessions/current` as `ACTIVE`, and — the tablet having received no
close — a new negotiation would hand remote control back.

`BrowserPendingRemoteSessionCloseStore` (behind the domain
`PendingRemoteSessionCloseStore`, so domain and presentation do not know it is
`localStorage`):

* stores `[{ "id": <remote session UUID>, "at": <ms> }]` and nothing else — no
  User JWT, user id, device id, SDP or ICE; a session id authorizes nothing;
* entries expire after 12 h, at most 8 are kept, corrupt or foreign values are
  ignored, storage errors never throw (the in-memory protection still holds);
* it is a deny list: an id in it is never shown as an assistance. It is read once
  per page before the first `GET /remote-sessions/current`. If that read lists
  the id as live, the close is resumed at once; if not, the entry is removed.
* signing out keeps both the in-memory set and the store, so signing in again
  never brings it back.

### Closed elsewhere

`DEVICE` and `SYSTEM` closes keep their path (`remote-session:closed` → the
session ends at once, REST afterwards). When the console's own close races
with them, or the event was missed, the close answers `200` with their
`endedBy`, and that is a confirmation like any other; whichever arrives first
— the event or the `200` — settles the pending close, and the other is
ignored. Seen on the T10A: a tablet that lost its
server stops the assistance on its own and closes it (`endedBy DEVICE`) when it
comes back; a tablet away longer than the 60 s grace gets `endedBy SYSTEM`. Both
end the console's view without a request of its own.

### Contract notes

* There is no event to leave the session room. After FINALIZAR the console no
  longer joins, but its socket — still connected — keeps counting as the
  technician's participation, so while the close is unconfirmed and the socket
  stays up, the backend's automatic close does not start. Only the console's own
  retries close it then. A disconnection (F5, closed tab, network) does start the
  60 s grace. The idempotent close (`200` on a session already `CLOSED`) now
  exists and is what the retries rely on; a `remote-session:leave` would still
  make this simpler and remains only proposed (`remote_control_backend`).
* The tablet receives `remote-session:closed` only when the close commits: until
  then it sees the peer connection and its channel go (at once), and decides on
  its own what to do with its capture.

## Reads in flight

`GET /remote-sessions/current` follows the policy of the other collections, with
one difference that matters for security:

```text
no read in flight            -> start one
read in flight + request     -> mark it stale (a flag, not a queue)
stale read answers           -> answer DROPPED, read again
fresh read answers           -> applied
```

The device list may show an old answer for an instant; a remote session may
not, because an old `ACTIVE` would hand remote control back for that instant.
A `401` is never dropped. Signing out discards whatever is in flight. The
pending close, activation and creation flags are fields of the BLoC, so a read
answered in the middle of FINALIZAR keeps the session ended.

A read made only because a text of the device changed (`device:updated`) is the exception to
the failure rule: a network cut, a `5xx` or a `429` leaves the session verified and the
control on. `401`, `403`, `404` and a session that is gone keep their meaning. See
[DEVICE_ALIAS.md](DEVICE_ALIAS.md#during-an-assistance).

## WebRTC failure

```text
RTCPeerConnectionState.failed (or the offer not relayed, or out of time:
see "A negotiation that never fails" below)
  peer connection, channel and track released at once
  recovery attempt planned (its place in the schedule)
attempt's time comes
  authority check -> GET /remote-sessions/current
GET answers the same session, live, read after the attempt started
  + still failed (nothing restarted it meanwhile)
  + socket connected, room joined, tablet in it
    -> one new negotiation: new peer connection, new data channel, new offer
GET fails
  -> the attempt is spent, the next one is planned and reads again
```

The schedule (`TechnicianConsoleCoordinator.defaultWebRtcRecoveryDelays`):

```text
attempt 1   at once
attempt 2   5 s after the failure that asks for it
attempt 3   15 s after
attempt 4   30 s after
then        nothing on its own: REINTENTAR CONEXIÓN, a socket reconnection,
            an F5 or a new assistance
```

Bounds:

* at most four automatic attempts in a run of failures; a connection that
  really works again (`connected` + `control` open), a socket reconnection, a
  new session, REINTENTAR and — since Prompt 27 — the tablet coming back into
  the room while a recovery is needed give the schedule back;
* one attempt at a time: a failure reported while one is planned or reading
  REST is what that attempt is already about;
* the failed peer connection is released before the new one exists, so there
  are never two, and the new negotiation has its own generation: late callbacks,
  acknowledgements, tracks and data channel events of the old one are dropped;
* a close that arrives while an attempt waits or reads wins: no offer goes out;
* no new `RemoteSession` is created and no acceptance is asked for again.

While an attempt is planned the console says *Se perdió la conexión con el
dispositivo. Reintentando...*; once the schedule is spent, *No se pudo
establecer la conexión remota.* Both offer **REINTENTAR CONEXIÓN**, which goes
through REST like every automatic attempt.

### Without ICE servers (Prompt 37)

Every negotiation, the first one and each recovery, asks the backend for its ICE
servers before anything of WebRTC exists. It changes nothing above:

```text
the backend cannot answer    WebRtcFailed -> the same schedule, REST first
the backend refuses          no attempt is planned: what it contradicts is read
                             again (the session, the user, or both). Only a 401
                             is also retried, on the same schedule
the session ends meanwhile   the request is aborted; what arrives late creates
                             nothing
```

An assistance is never closed because its servers could not be obtained, and a
configuration never keeps one alive. Credentials kept from an earlier negotiation
go with the session: FINALIZAR, any close, a sign out, a revocation. See
[ICE_TURN_INTEGRATION.md](ICE_TURN_INTEGRATION.md).

### A negotiation that never fails (Prompt 36)

ICE may stay `new` or `checking` without ever reporting `failed`, and the
recovery above then never started. Each negotiation now has a watchdog until it
works (`connected` + `control` open): 20 s to build and relay the offer, 20 s
from the answer to `connected`, 20 s for the channel. The wait for the answer
keeps its own deadline (*Unanswered offer*), because a person may be deciding.

Out of time it is a failure like any other — released, then the same schedule,
REST first, the same single attempt at a time — and nothing else: the
`RemoteSession` is not closed, no new one is created, nobody is asked for
consent by the console, and remote control still waits for its own authority.
The console says *No se pudo establecer la conexión de video. Reintentando...*
until one works. With a path that never exists the run is over about two and a
half minutes after the loss. Details: [WEBRTC_WATCHDOG.md](WEBRTC_WATCHDOG.md).

What the tablet does with the new offer is the tablet's decision. It reuses its
running screen capture for a short window (20 s) after its peer connection went
away; past that, Android asks the user for MediaProjection consent again, and
the web never works around it. Since `remote_control_device` Prompt 31 the
tablet also replaces a peer connection it still reads as `connected` when the
offer comes from a web connection it never answered and its authority is
confirmed.

### Root cause of the UDP cut (Prompt 23 follow-up)

Reproduced on the T10A, browser UDP blocked for 90 s with a temporary Windows
Firewall rule (removed afterwards), on the code before this change:

```text
UTC          web (Chrome)                       tablet
15:30:51.3   UDP blocked
15:30:57.4                                      peer disconnected
15:30:58     peer disconnected
15:31:07.4                                      peer failed, capture orphaned
15:31:08     peer failed, GET current
15:31:11     GET ACTIVE -> offer 1 (recovery)   answered, capture reused
15:31:31     peer failed (ICE, UDP still cut)
             GET ACTIVE -> offer 2              answered (replacing gen 15)
15:31:49     peer failed -> "budget exhausted"
             "No se pudo establecer la conexión remota."
15:32:21.7   UDP back                           nothing more ever arrives
```

Each new peer connection failed 17–20 s after its offer while UDP was blocked.
The two attempts of the old budget ran back to back and were spent 31 s before
the network came back; nothing re-armed them afterwards — no timer by design,
and the socket, being TCP, never reconnected.

In the earlier run of `remote_control_device` Prompt 31 (11:33–11:35 local)
the tablet received no offer at all. The web logs of that run are gone; the
most likely path, consistent with the code, is that the recovery's single
`GET /remote-sessions/current` failed during the cut (`NetworkFailure`):
the recovery then waited for a read nobody would make, for good. That path
is covered by a test (`a REST read failing during the outage does not park
it`); it was not reproduced on the device.

A second defect was found while fixing it: a read that fails twice in a row
leaves the same `RemoteSessionState` twice, which a stream listener never sees.
`RemoteSessionState.failedAuthorityCheck` now makes every failed answer to a
check observable.

## Unanswered offer

The tablet answers an offer only after Android's MediaProjection consent
(`remote_control_device`, docs/webrtc/SCREEN_SHARING.md, *Answering an
offer*): a person deciding, which takes as long as it takes. Nothing in the
protocol tells the web the tablet is waiting for consent, and the same silence
is what an offer refused by the tablet (authority suspended, Android stopped
the capture in this session), an offer lost in signaling, or a tablet that
lost its own room look like. There is no `remote-session:peer-left` and no
negotiation id (docs/backend/REALTIME.md).

What the web knows, and uses:

| Fact | Source |
| --- | --- |
| the offer reached the tablet's namespace | relay ACK `delivered: true` |
| the session is still live and this technician's | `GET /remote-sessions/current` |
| the session ended | `remote-session:closed`, or that same GET |
| the tablet answered | `webrtc:answer`, or the peer connection reaching `connected` |

What it cannot know: *why* there is no answer.

So:

```text
offer relayed
  answer deadline armed (WebRtcSessionBloc.defaultAnswerDeadline, 30 s;
  defaultRecoveryAnswerDeadline, 10 s, for an offer made by the recovery
  since Prompt 27 — see "Fast recovery when the tablet is back")
deadline passes without an answer
  the negotiation is reported unanswered — NOT failed, NOT torn down:
    "El dispositivo todavía no respondió. Si la tablet pide permiso
     para compartir la pantalla, debe aceptarse allí."
    REINTENTAR CONEXIÓN offered
  a recovery attempt is planned, on the same schedule as a failure
attempt's time comes
  GET /remote-sessions/current
    null / CLOSED        -> the assistance ends
    failure              -> the attempt is spent, the next one reads again
    live + still silent  -> that negotiation alone is replaced
                            (released first; never one that got its answer)
a late answer, while the negotiation is still there
  -> applied to it; nothing is replaced
```

Nothing here ends an assistance: only FINALIZAR, the tablet or the backend do.
The notice stays across the replacements until the tablet answers.

Why a replacement is safe while Android's dialog is open: the tablet
deduplicates capture requests per session (`MediaProjectionScreenCaptureClient`,
`_starting`), so a replacing offer joins the dialog already on screen, and the
grant goes to the newest negotiation. Seen on the T10A (below): one dialog.

Bounds: the schedule above — four automatic offers at most for a silent tablet,
then only REINTENTAR; the last negotiation is kept so that a consent given
later still connects.

## Fast recovery when the tablet is back (Prompt 27)

### Why the recovery took ~55 s

Seen on the T10A in `remote_control_device` Prompt 41 (B, C) and reproduced by
`technician_console_fast_recovery_test` › *reproduction* on the code before this
change (707 ms on a 600 ms deadline + 100 ms step, i.e. 30 s + 5 s):

```text
+0      tablet Wi-Fi cut; its socket drops, its authority is suspended
+~16    the web's ICE fails -> recovery attempt 1 at once -> REST -> offer
        the tablet is not in the room: the backend relays to nobody (delivered: true)
+~18-20 the tablet reconnects, confirms by REST, joins the room again
        -> the web receives remote-session:peer-joined ... and ignored it:
           readiness was already true, the event was treated as idempotent
+~46    the offer's 30 s answer deadline passes -> attempt 2 planned in 5 s
+~51-53 new offer -> answered at once (capture reused) -> ~+55 connected
```

Nothing was wrong with the deadline or the schedule; the console simply threw
away the one signal that said the offer had been lost.

### What `remote-session:peer-joined` means here

Read from `remote_control_backend` (`SignalingService.join`, `announceToPeer`)
and the copied contract (`docs/backend/REALTIME.md`, *Participant readiness*):

* it is emitted when a socket joins **after passing every check** (the session
  exists, is `CONNECTING`/`ACTIVE` and belongs to that participant), and is
  sent to the room of **that** session in the **opposite** namespace only. On
  `/technicians` it therefore always describes the tablet's side: another tab of
  this technician joining notifies the tablet, never this console;
* it is emitted only if **no socket of the joining side was already in the
  room** (`ownSideWasPresent`). So, received after this socket joined, it means
  "the tablet was not in the room a moment ago, and it is now";
* the tablet joins only once its own `GET /device/remote-sessions/current`,
  made after its socket came back, confirmed the session (`remote_control_device`
  Prompt 38/41);
* it carries no participant, socket id or negotiation id; delivery is best
  effort; there is no `peer-left`.

Consequence: an offer this console relayed **before** that event, and not
answered, reached a room the tablet had left — or a tablet socket that has
gone. Nobody holds it. It is not authorization for anything.

Not emitted — and the console falls back on the deadline — when the tablet's
new socket joins while the backend still holds its previous one (a half-open
socket the heartbeat has not evicted yet, up to `pingInterval + pingTimeout` =
20 s), and whenever the event is lost.

### Policy

```text
remote-session:peer-joined, after this socket joined, for the held session
  SignalingJoined.peerArrivals += 1          (readiness stays idempotent)
  coordinator -> WebRtcPeerArrived(id)
    current negotiation: WebRtcConnecting, offer relayed (ACK delivered),
      no answer, no remote description      -> isOfferLost
    offer still being built or relayed      -> nothing: it goes to the tablet now
    answered / connected / ICE disconnected -> nothing: progressing, or ICE may
                                               recover on its own
  coordinator, on isOfferLost or WebRtcFailed:
    schedule given back (a reconnected tablet is a new situation)
    attempt now -> GET /remote-sessions/current (always REST first)
      live, same id, still lost/failed, socket + room + tablet in it
        -> lost negotiation released, one new peer connection, one new offer
      null / CLOSED / failure -> as for any attempt
```

* **Duplicates**: one replacement per lost negotiation. A second arrival while
  the REST read is in flight finds the attempt already running; one arriving
  before the new offer is relayed cannot mark it lost (not delivered yet).
  Arrivals come only from the tablet's own reconnections, never from anything
  the console sends: no loop can be built from them.
* **Order**: the relay ACK and the event travel on the same WebSocket. When the
  ACK came first, the console has already recorded the offer as delivered when
  it handles the event (one WebSocket frame is handled to the end before the
  next one); when the event came first, the offer is still "not delivered" and
  is left alone — it went to the tablet already in the room.
* **A late answer** to an offer taken for lost is applied, and nothing replaces
  it any more. An answer arriving before the replacement's relay ACK is
  ignored. An answer already on the wire when the replacement is relayed cannot
  be told apart (no negotiation id) — unchanged residual risk, bounded by ICE
  and the schedule.
* **Generations**: unchanged. The lost negotiation is released before the new
  one exists; its ICE, state, track and channel callbacks are dropped.

### Timeouts

| What | Before | Now |
|---|---|---|
| first offer of an assistance (MediaProjection consent) | 30 s | 30 s |
| offer made by the recovery (failure, unanswered, lost, REINTENTAR) | 30 s | **10 s** (`defaultRecoveryAnswerDeadline`) |
| lost offer, tablet back in the room | deadline + step | **at once**, REST first |
| schedule `[0, 5, 15, 30] s`, 4 attempts | — | unchanged; given back by an arrival |

Since Prompt 36 an answered offer has 20 s more to connect
(`defaultEstablishmentTimeout`).

The 10 s deadline is the fallback when the event does not come. A tablet that
still holds its capture answers in about 0.5 s (T10A); one that needs a new
consent shows one dialog whatever the number of offers. It also fits the
tablet's 45 s orphan-capture window, counted from its rejoin: lost at +16, back
at +20, replaced at ~+31.

### Authority untouched

The arrival only changes *when* an attempt runs. Remote control is still
`_publishControlAuthority` alone (a test checks an arrival during the
post-reconnection check gives nothing back); the tablet still refuses offers and
commands without its own confirmed session. FINALIZAR, the idempotent close,
the pending-close store, command validation, DRAG, the tablet's C2, heartbeat
and watchdog, the video gate and the `SYSTEM` close are untouched.

### Indicator (Prompt 26)

Unchanged rules. A lost offer and its replacement read *Recuperando
transmisión* (renegotiating) — a new offer is never "recovered" —, and
*available* needs connected + `control` open + picture displayed. A lost
`peer-joined` no longer leaves the notice for long: the fallback's answered
offer is evidence.

### Seen on the T10A (2026-11-26)

T10A `LSTT10M2026081504`, Android 16. Isolated environment, nothing shared
touched: a second installation `com.example.remote_control_device.p27test`
("P27 prueba", `git archive` of `remote_control_device` `main` `0cc0b3b`, debug,
its own enrolment `948-739-212`); the exported `remote_control_backend` `main`
`18a413f` (heartbeat 10/10) of Prompt 42, with its own `node_modules`, on
`127.0.0.1:3200` over a **new** disposable embedded PostgreSQL; the device
repository's `fault_relay.js` on `:3010` behind the existing dev tunnel; this
branch served by `flutter run -d web-server` on `localhost:5173` in Chrome. The
shared backend on `:3000` and Neon were not touched; the main app was not
modified. Tablet Dart logs from its VM service (clock −0.655 s, converted),
web logs and `inbound-rtp` (frames decoded, every second) from test hooks
injected in the page; one hook could drop `remote-session:peer-joined` frames
(E, E2). Wi-Fi cut with `adb shell "svc wifi disable; sleep N; svc wifi enable"`.
The accessibility toggle, PERMITIR and every capture dialog by the user; no
mobile-mcp, no UiAutomation, no `am force-stop`. Times from the cut.

| Run | What | Seen |
|---|---|---|
| **A** normal | session `f62f5f5f` | one offer; answered 3.8 s later (consent); Recientes, Atrás confirmed |
| **B** Wi-Fi 5 s | | web ICE failed +15.67, offer +15.69 **lost**; tablet socket +17.43, REST +17.80, joined +17.90; `peer-joined` +17.88 → replacement **+17.89**; tablet `capture reused` +17.99; answer +18.12; **connected +18.23**, first frame **+18.7**; Recientes/Atrás confirmed on the new channel |
| **C** Wi-Fi 9 s | | failed +16.27, offer +16.30 lost; `peer-joined` +17.95 → replacement +17.96; capture reused; **connected +18.28**, first frame **+19.02** |
| **D** lost offer, forced | relay refused the tablet's `/devices` 25 s + 5 s cut | offer +15.93 lost; no event → 10 s fallback, replaced +32.28 (lost too); tablet back +37.05; `peer-joined` +37.52 → replacement **+37.53**; connected +37.87, frame +38.26; capture reused. Old code: next offer ≈ +51 |
| **E** `peer-joined` dropped, 5 s | | the tablet rejoined at +9.96, before the web's ICE failure (+16.59): the failure's offer reached it; connected +17.05 |
| **E2** dropped + socket refused 20 s | | offer +16.66 lost; tablet back +22.15 (event dropped); overdue **+26.66** (10 s); replaced +31.69; **connected +32.09**. Old code: offer ≈ +51.7 |
| **F** three 5 s cuts, 30 s apart | | one new peer per cut; connected +17.3, +16.0, +17.0 after each cut; 1 peer open of 17 created; in F2 `peer-joined` arrived while ICE was still `disconnected`: nothing replaced, the failure 5 s later offered at once |
| **G** `SYSTEM` during recovery | session `117c0834`, Wi-Fi 95 s | offers +16.50, +32.14, +59.14 (10 s + schedule); backend `SYSTEM` (`DEVICE_ABSENT`) +74.45 → peer closed, attempt 4 cancelled, no offer after; tablet ended at +75.2; back at +101: gone, no rejoin |
| **H** FINALIZAR during recovery | socket refused 25 s + 5 s cut | offer lost +15.76; FINALIZAR +29.30 while attempt 2 waited: peer closed, close confirmed `TECHNICIAN` +29.34, nothing offered; tablet saw it gone +31.50, capture stopped, no rejoin |
| **I** new assistance | `117c0834` | PERMITIR and a new capture consent; connected; Recientes/Atrás confirmed |

Unplanned **X**: a lone Atrás on the test app's root screen destroyed its
activity (Flutter engine detached) — a procedure error, not a code path of this
change. Relaunched, the tablet rejoined `f62f5f5f` at +42.9 with the drop hook
armed: replaced through the schedule at +57.8, a new consent (its capture had
died with the engine), connected +61.3. Recovery without the event, bounded.

Capture: 3 consent requests in the whole run (A, X, I); every cut reused the
running capture (8 times). After the runs: no live session in the isolated
backend, the test app uninstalled, every temporary process stopped.

**Against the ~55 s of Prompt 41**: 5 s cut 18.2 s to connected / 18.7 s to the
first frame; 9 s cut 18.3 / 19.0 s. What is left is outside the console:

```text
+5.3        Wi-Fi back
+~15.7      Chrome declares ICE failed (disconnected +5.7, failed 10 s later)
+~17.4      the tablet's socket.io reconnects (its backoff after the cut)
+~17.8      the tablet's REST confirmation; +17.9 rejoined
+0.01 s     the console's reaction to peer-joined (REST read ~5 ms on the
            isolated database; ~0.3-2.5 s on Neon)
+0.2-0.3 s  answer; +0.1 s ICE; +0.5 s first frame
```

Observation, not a defect of this change: while the automated Chrome window
was occluded (`visibilitychange` → hidden) the renderer attached the new track
only when the page became visible again (C: frames decoded from +19.0, picture
attached +57.7 when the tab was looked at). The indicator said *recovering*
until then, which is what it saw. In D too (attached the instant the page was
visible again); with the page visible (E2, F, I) the picture followed the
connection within a second.

### Limits and residual risks

* **No event, no speed-up.** When the backend still holds the tablet's previous
  socket (half-open, ≤ 20 s) or the event is lost, the 10 s fallback and the
  schedule recover it (E2: +32 s; X: +58 s with the 15 s step).
* **The 10 s recovery deadline** may replace an offer while Android's consent
  dialog is open after a long outage; the tablet keeps one dialog and grants the
  newest offer. A user slower than ~90 s spends the schedule; the last
  negotiation is kept, as before.
* **A tablet that flaps** reconnects → one offer per arrival. Each needs its own
  reconnection and REST confirmation; there is never more than one peer.
* **An answer already on the wire** when an offer is replaced is still
  indistinguishable. Proposal for `remote_control_backend` (not implemented): an
  optional `negotiationId` in `webrtc:offer`, relayed as is and echoed by the
  tablet in its `webrtc:answer`, so either end can drop an answer of another
  negotiation. A `remote-session:peer-left`, emitted when the last socket of a
  side leaves the room, would also let the console know an offer is lost before
  it is sent.
* **Neon** adds its read latency to every attempt (REST first is kept on
  purpose).

### Tests (Prompt 27)

* `technician_console_fast_recovery_test` (28, everything real but transports):
  the reproduction (707 ms before, ~5 ms now), and the 30 cases of the prompt —
  normal offer, lost offer, valid return, immediate offer, answered offer, a
  late answer after the mark, two events, another session, readiness heard
  before the ACK, old peer `connected`, ICE `failed` with an attempt waiting,
  ICE `disconnected`, a late answer to the old offer, old ICE, socket down and
  back, ONLINE without rejoin, REST not confirming, no event (10 s fallback),
  first offer keeps 30 s, spent schedule, `SYSTEM` (REST and event), FINALIZAR,
  pending close, `remote-session:closed`, new assistance / consecutive
  sessions, three cuts with video and control back, an arrival never giving
  control back. With the arrival handling removed, 13 of them (and the
  coordinator test below) fail.
* `webrtc_session_bloc_answer_deadline_test` (+7): when an offer is lost and
  when it is not, the replacement, the recovery deadline.
* `realtime_blocs_test` (+2, one rewritten): arrivals counted, the ACK is not
  one, another session / before the ACK / after a reset.
* `remote_transmission_monitor_test` (+3): lost offer → recovering until the
  picture; fallback without the event; an arrival on a healthy transmission.
* Changed expectations, both encoding the old idempotence:
  `technician_console_coordinator_test` › *repeated readiness …* now sends the
  events before the offer is relayed (and a new test covers after: one
  replacement); `technician_console_session_recovery_test` › *the recovery
  never leaves two peer connections* now has the tablet answer first.

## Seen on the T10A (2026-11-18)

T10A `LSTT10M2026081504`, Android 16, `remote_control_device` `main`
(`4a6b67e`, Prompt 31 merged; debug APK installed 11:19 local, code unchanged
since `7e2f6a6`), backend `main` `07b7c74` (`dist` built 08:38) through the VS
Code dev tunnel, this console served by `flutter run -d web-server` on
`localhost:5173`. Both clients on Google STUN, no TURN. Times UTC (local
−3 h). PERMITIR and every MediaProjection consent were given by hand on the
tablet; no mobile-mcp, no UiAutomation. Tablet Dart logs read from its debug VM
service, native ones from logcat.

**Real UDP cut, with this change** (session `eda944ec`, ACTIVE, 90 s):

```text
15:54:43.2   UDP blocked
15:55:00     web peer failed; attempt 1 at once -> offer, answered
15:55:21     failed again; attempt 2 planned in 5 s -> offer at 15:55:28
15:55:47     failed again; attempt 3 planned in 15 s -> offer at 15:56:05
15:56:13.6   UDP back
15:56:13.9   tablet: peer connected; web: connected, control open
15:57:28     Recientes, 15:57:33 Atrás: accepted by Android on the new channel
```

Four generations on the tablet, one at a time, each `capture reused`: one
MediaProjection (`TYPE_SCREEN_CAPTURE`) throughout, no dialog. The console said
*Reintentando...* with REINTENTAR CONEXIÓN while attempts waited.

**FINALIZAR during a recovery** (same session, second 60 s cut): pressed while
attempt 2 was connecting; peer closed at once, `endedBy TECHNICIAN`, tablet
withdrew control and stopped the capture (`Media Projection: null`), no offer
afterwards.

**F5 on the session left stuck by the old code**: recovered on its own
(`GET current` → offer → `recovery offer accepted: replacing generation 16`,
capture reused).

**Unanswered offer** (session `3058bafe`, CONNECTING): the user left Android's
dialog open for 98 s.

```text
16:04:24   offer; tablet: capture permission requested
16:04:54   web: answer overdue, notice shown; GET ACTIVE
16:04:56   offer replaced; tablet: recovery offer accepted (gen 31 -> 32)
16:05:34   replaced again (gen 32 -> 33), after its own deadline and wait
16:06:02   consent granted — the one dialog, no second request
16:06:04   answer of the newest generation; connected; control open
16:06:06   ACTIVE; Recientes and Atrás accepted by Android
```

Not shown on the device, covered by tests only: a `SYSTEM` close while an
attempt waits, a REST read failing during a real cut, a late answer arriving
while the attempt reads REST, a socket down when an attempt runs, ICE
`disconnected` recovering on its own.

## Seen on the T10A (2026-11-19) — presence and FINALIZAR

T10A `LSTT10M2026081504`, Android 16, `remote_control_device` `main` (`e40b39f`),
backend `main` (`f7eba5a`, `node dist/main` on `:3000`, Neon) shared and left
running; the tablet through the VS Code dev tunnel. This console in debug
(`flutter run -d web-server`, `localhost:5173`) pointed at an isolated relay on
`127.0.0.1:3101` that forwarded REST and the `/technicians` WebSocket to the
backend and could delay, drop or cut them (control port `3102`, logs without
headers or bodies). Only the console went through it. Times UTC; the tablet's
clock runs ~0.2 s behind. PERMITIR and every MediaProjection consent were given
by hand; ADB only for `input tap` on SOLICITAR ASISTENCIA, `cmd wifi`,
`screencap` and `logcat`. No mobile-mcp, no UiAutomation.

**A. Presence** (session `a58493da`, ACTIVE). Tablet Wi-Fi off at 17:21:42.8;
`device:presence-updated` → `GET /devices` at 17:22:29: header **Offline**,
session still *En curso*. Wi-Fi on at 17:22:38; event → `GET /devices` at
17:22:54: header **Online**. No `GET /remote-sessions/current` was caused by
either event. The tablet then closed the session itself (`endedBy DEVICE`, its
own policy after losing the server), which the console handled as a remote close.
A first attempt left the tablet away longer than the grace period: `endedBy
SYSTEM` at 17:18:30, peer released at once.

**B. Normal FINALIZAR** (session `0d67c7c3`):

```text
17:27:02.146  finalized locally
17:27:02.154  peer connection closed (+8 ms)       tablet: SCTP "User-Initiated Abort"
17:27:02.187  close attempt 1 (POST leaves)
17:27:04.635  POST 200 (2442 ms, Neon)            tablet: capture stopped
17:27:04.638  close confirmed -> "Asistencia finalizada."
```

**C. Slow POST** (session `c69965d8`, relay delaying the close 8 s): peer closed
at +3 ms, the tablet's channel aborted at once. The client gave the first POST up
after 10 s while the backend committed it at 10.5 s — a close that **arrived and
lost its answer**, for real: retry 2 s later → `409` → `GET /remote-sessions/:id`
`CLOSED` → confirmed. (Contract of that date. Since the idempotent close the
retry answers `200` with the original close — see the 2026-11-20 runs below.) **F**: this session itself was a new assistance started
normally right after B's confirmed close.

**D/E/F5. Failing POST, reconnection, reload** (session `7485747a`, relay
dropping every close before the backend):

```text
17:30:40.866  finalized locally; peer closed +3 ms; tablet channel aborted
17:30:40–47   attempts 1–3 dropped; retries 2 s, 5 s; localStorage holds only
              [{"id":"7485747a-…","at":…}]
17:31:04      F5: "finalized before this page: 1"; GET current -> still ACTIVE
              -> kept ended, no join, no offer; close resumed (dropped)
17:31:20.3    relay cut: socket and REST down 8 s
17:31:37.7    socket back -> fresh schedule, attempt at once (dropped);
              GET current ACTIVE -> still ended; no join, no offer
17:31:54.7    relay back to normal
17:32:02.2    attempt 8: POST 200 -> confirmed; store empty;
              tablet: "El técnico finalizó la asistencia."
```

The session never showed as live, the video never came back and nothing was
offered after FINALIZAR, in any run. Not reached on the device: the exhausted
schedule's *no se pudo confirmar* banner (the reconnection restarted it), a
`500` from the backend, a drag held while pressing FINALIZAR — covered by tests.
When the relay dropped a connection Chrome resent the same POST once by itself
(two log lines per attempt); harmless, the close names one exact session.

## Seen on the T10A (2026-11-20) — idempotent close

T10A `LSTT10M2026081504`, Android 16, `remote_control_device` as installed.
Backend `main` `f5b8a1c` (idempotent close), shared `nest start --watch` on
`:3000`, Neon; not edited, not restarted, its branch untouched. This console in
debug (`flutter run -d web-server`, `localhost:5173`) through an isolated relay
on `127.0.0.1:3101` (control `3102`, scratchpad only, logs without headers or
bodies) that could drop the answer of a close **after** the backend had
committed it, and replay an authorized close with the console's User JWT held
in memory only (never logged or shown). Only the console went through it.
PERMITIR and every MediaProjection consent were given by hand; ADB only for
`input tap` (SOLICITAR ASISTENCIA, the tablet's FINALIZAR ASISTENCIA) and
`screencap`. No mobile-mcp, no UiAutomation. Times UTC.

| Run | Session | What happened | Result |
|---|---|---|---|
| **E** SYSTEM | `085e2c82` | consent not given within the `CONNECTING` TTL: backend closed it 13:07:51.093 | console: `remote-session:closed endedBy=SYSTEM`, peer released; two authorized closes afterwards → `200`, `endedBy SYSTEM`, same `endedAt` |
| **A** normal | `2d2f934b` | FINALIZAR 13:23:22: finalized locally, peer closed, attempt 1 in the same instant | `POST` `200` in 2.6 s → `close confirmed endedBy=TECHNICIAN`, no `GET /remote-sessions/:id`; tablet: *El técnico finalizó la asistencia.* |
| **B** repeated | `2d2f934b` | two authorized closes on the `CLOSED` session | `200` both, `endedBy TECHNICIAN`, `endedAt` 13:23:24.553 unchanged; request `COMPLETED` |
| **F** new assistance | `496fa1fc` | started normally after A; while `ACTIVE`, the old close of `2d2f934b` replayed | `200` describing `2d2f934b` only; `496fa1fc` stayed `ACTIVE`, video and control on screen |
| **D** lost answer (browser resend) | `496fa1fc` | first answer dropped after commit (13:26:28.155); Chrome resent the same `POST` by itself | resend `200` with the original `endedAt` → confirmed at the first attempt, one transition |
| **D** lost answer (console retry) | `e27e6143` | first answer **and** Chrome's resend dropped after commit (13:30:51.516) | `retry 1/4 in 2000 ms` → attempt 2 → `200` → confirmed; *Confirmando el cierre…* meanwhile, INICIAR disabled, no peer, offer or join; pending-close entry removed; one transition |
| **C** DEVICE | `da749273` | tablet FINALIZAR 13:29:03.964 | console: `remote-session:closed endedBy=DEVICE`, peer closed; two authorized technician closes → `200`, `endedBy DEVICE`, same `endedAt` |

After the runs: no live session (`GET /remote-sessions/current` → `null`),
every request of the day `COMPLETED`, the tablet idle on SOLICITAR ASISTENCIA,
the relay and the debug server stopped.

Not reached on the device (covered by tests): a `409` on a live session, a
`200` describing another session, a `500`, an F5 with a close pending against
the new backend, a close racing with `remote-session:closed`.

## Transmission indicator (Prompt 26)

**Problem.** Since `remote_control_device` Prompt 40 the tablet drops its screen
frames before the encoder whenever it loses its authority (its socket, or a
check it could not confirm). MediaProjection, the peer connection and the
`control` channel all stay up, so the console kept showing the last frame as if
it were live — and tells the technician nothing.

**What the tablet tells the console about it: nothing.** No DataChannel message,
no Socket.IO event, no REST field says "paused" or "resumed"
(`remote_control_device` `ScreenCaptureTransmission.kt`, docs/remote_session/
LIFECYCLE.md, *Video during an authority loss*). The indicator is therefore built
only from signals the console already has, and says *puede* / *podría* whenever
it is inferring.

### Signals

| Signal | Source | What it proves |
|---|---|---|
| ICE `disconnected` / `failed` | this browser's peer connection | confirmed: nothing can arrive |
| `/technicians` socket down | this browser's socket | the console cannot hear presence or closes: unknown |
| tablet `OFFLINE` | `device:presence-updated` → `GET /devices` | confirmed by the backend; the tablet suspends the moment it loses its socket, so *inferred*: paused |
| command answered `session_not_active` | the tablet, over `control` | the tablet does not hold the session confirmed: *inferred*: paused |
| tablet in the room (`peer-joined`, join ACK `peerJoined: true`) | backend | the tablet rejoins **only with its authority confirmed** — the same moment it lets frames through again |
| a new offer answered (`connected` after a negotiation) | peer connection | same: it answers only with its authority confirmed |
| a command acknowledged `ok` | the tablet | same |
| picture on screen | the renderer (`isPictureDisplayed`) | a track of this negotiation is being drawn |

Never used: `framesReceived`, a timer, or "the picture has not changed". A still
screen is a legitimate screen, and a working ICE connection says nothing about
frames held back on the tablet.

### States

`RemoteTransmissionMonitor` (pure reducer) → `RemoteTransmissionCubit` (reads
`RemoteSessionBloc`, `WebRtcSessionBloc`, `TechnicianRealtimeBloc`,
`DevicesBloc`, `SignalingJoinBloc` and `remote-session:peer-joined`; writes to
none of them). First match wins:

```text
no live session (Idle, Ending = FINALIZAR, closed)   hidden
never connected in this page                          hidden (existing lines)
WebRtcFailed, attempt planned                         recovering     (placeholder)
WebRtcFailed, none left                               unavailable    (placeholder)
ICE disconnected                                      interrupted    "Conexión interrumpida"            confirmed
socket down                                           unconfirmed    "Sin conexión con el servidor"
socket back, GET /devices or join not done yet        recovering     "Recuperando transmisión"
socket back, GET /devices or join failed              unconfirmed    "Estado del dispositivo sin confirmar"
tablet OFFLINE                                        interrupted    "Conexión interrumpida" (+ en pausa)  confirmed offline, inferred pause
tablet back online / not in the room, no evidence     recovering
command refused session_not_active, no evidence       possiblyPaused "Transmisión posiblemente pausada"
after any of the above: not connected + channel + picture   recovering
otherwise                                             available      (no notice)
```

* **Interrupted / unconfirmed / possibly paused**: a card in the middle of the
  picture on a 35 % veil — the last frame stays visible. **Recovering**: a
  discreet strip at the top. **Available**: nothing; no permanent badge.
* With no peer connection (failed, being replaced) after a transmission was
  seen, a black panel takes the place of the picture with the same words. No
  renderer: no frame of the broken peer connection stays on screen.
* *Recovered* is never "the socket came back": it needs presence and the room
  read again on the new socket, the tablet back with evidence, and a connected
  negotiation with its `control` channel open and a picture on screen.

### Authority untouched

The notice is drawn under an `IgnorePointer` (a click on it still reaches the
tablet — tested by tapping the card), and the cubit adds no event to any BLoC.
Remote control is still decided by `_publishControlAuthority` alone: a tablet
reported offline does not pause it (the tablet refuses on its side), and a
notice going away does not resume it. Command validation, DRAG, C2 locks,
FINALIZAR, the idempotent close, the pending-close store and session recovery
are unchanged.

One behaviour changed next to it: **REINTENTAR** (the error banner's and the
pause notice's) now re-reads `GET /devices` together with
`GET /remote-sessions/current`, the two reads a reconnection makes. Found on the
T10A (run D below): the session was confirmed but the notice stayed
*sin confirmar* until the next presence read.

### Identity

Memory is per session id: another id — a new assistance, or REST answering
another session — starts from nothing. A WebRTC state about another session is
ignored, and callbacks of a replaced peer connection never get here (the WebRTC
BLoC drops them by generation). `RemoteSessionEnding` hides everything at once,
whatever arrives afterwards.

### Limits

* **A tablet suspended with its socket up** (a failed check after its own
  reconnection) is visible only through `session_not_active` on a command. The
  backend notices a half-open tablet socket late (seen: ~25 s); until then the
  console may show no notice over a frozen frame.
* **Presence lags.** `device:presence-updated` → `GET /devices` takes the
  backend's detection time plus a round trip.
* **A lost `peer-joined`** (best effort delivery) leaves *Recuperando
  transmisión* until another evidence: an answered offer, an `ok` command, or
  the next reconnection. Since Prompt 27 the answered offer comes on its own:
  the recovery deadline (10 s) replaces the lost offer, and its answer is the
  evidence.
* For an instant the strip can read *unavailable* before *recovering* (the
  WebRTC BLoC reports `failed` before the coordinator plans its attempt, and
  the coordinator clears the plan before the new negotiation). Same frame; seen
  only in the log.

### Proposed for another prompt (not implemented)

A positive signal from the tablet would replace every inference above. The
smallest one, in the `control` channel the tablet already owns:

```json
{ "type": "screen_state", "state": "paused" | "live", "reason": "authority" | "projection" }
```

sent by `remote_control_device` when its gate closes or opens (and once after
the channel opens). It needs a `remote_control_device` change first, then
docs/CONTROL_CHANNEL.md; nothing in the backend. Until then the console keeps
saying *puede* / *podría*.

### Seen on the T10A (2026-11-20) — transmission indicator

T10A `LSTT10M2026081504`, Android 16, `remote_control_device` as installed.
Backend `main` `f5b8a1c`, shared on `:3000`, Neon; not edited, not restarted.
This console in debug (`flutter run -d web-server`, `localhost:5173`) through an
isolated relay on `127.0.0.1:3101` (control `3102`, scratchpad only, logs
without headers or bodies) that could cut the console's WebSocket and answer
REST `503`. Only the console went through it. PERMITIR and both MediaProjection
consents were given by hand; ADB only for `input tap` (SOLICITAR ASISTENCIA),
`input keyevent`, `cmd wifi` and `screencap`. No mobile-mcp, no UiAutomation.
The other device attached to ADB was not touched. Times local (UTC −3).

| Run | Session | What was done | Seen |
|---|---|---|---|
| **A** normal | `16addf9c` | assistance started, Recientes + Atrás | `available` throughout, no notice; *Atrás enviado* |
| **B** console socket cut (WebRTC up) | `16addf9c` | relay `socket=down` 14:45:55 | `unconfirmed/serverUnreachable` at once, *Sin conexión con el servidor*, control paused. The tablet's Recents (via ADB) **did** appear on the picture: the tablet kept transmitting, and the notice had only said *podría* |
| **C** recovery | `16addf9c` | relay back 14:46:18 | socket back 14:46:24 → `recovering/reconnecting` → `available` 14:46:25 (`GET /devices` + join ACK `peerJoined: true`); control *listo* after its own check |
| **D** REST 503 | `16addf9c` | `rest=503`, socket cut 6 s, socket back with REST still down | `unconfirmed/stateUnconfirmed` *Estado del dispositivo sin confirmar* + error banner, control paused; REST back + REINTENTAR → control back, notice stayed until ACTUALIZAR (→ the REINTENTAR fix above) |
| **E** ICE cut | `16addf9c` | tablet Wi-Fi off 14:47:36–14:48:02 | 14:47:43 `interrupted/peerDisconnected` over the last frame; 14:47:53 `failed` → attempt 1, placeholder *Recuperando transmisión*, offer to a tablet still away; 14:48:08 backend reports it offline → `interrupted/deviceOffline`; 14:48:26 online → `recovering/awaitingDevice`; 14:48:28 `peer-joined` → `recovering/renegotiating`; 14:48:30 unanswered offer replaced; 14:48:35 connected, picture → `available`; no new consent |
| **F** FINALIZAR during a cut | `16addf9c` | Wi-Fi off 14:49:01, FINALIZAR on *Conexión interrumpida* | *Finalizando* at once, no notice; close confirmed 14:49:17 `endedBy TECHNICIAN`; no transmission transition afterwards (Wi-Fi back 14:49:26) |
| **G** new assistance | `03e5fb98` | requested, taken, accepted again | only `available/none` for the new id; FINALIZAR 14:51:13, confirmed `TECHNICIAN` |

Not reached on the device (covered by tests): *Transmisión posiblemente
pausada* (needs the tablet suspended while ICE and the console's socket stay
up), a `SYSTEM` close during a recovery, a join refused after a reconnection,
a `GET /devices` in flight across a reconnection.

After the runs: no live session, the tablet idle on SOLICITAR ASISTENCIA with
Wi-Fi on, relay and debug server stopped.

### Tests (Prompt 26)

* `remote_transmission_monitor_test` (31): healthy video, tablet without a
  screen yet, still screen, never connected, offline, ICE `disconnected` /
  `failed` with and without a planned attempt, socket down (and presence not
  trusted meanwhile), `GET /devices` failing / in flight across a reconnection,
  join refused then accepted, `session_not_active` and its evidence, socket back
  with WebRTC pending, peer recovered, presence back waiting for the tablet, the
  rejoin overtaking the offline answer, another session's `peer-joined`, ICE
  back vs a new negotiation, several cuts, `CLOSED` / `SYSTEM`, FINALIZAR,
  pending close, another session's WebRTC state, a new assistance.
* `remote_transmission_widget_test` (11, the whole console wired as in
  production): no notice while healthy (also after two minutes), ICE cut over
  the picture, socket cut and recovery, REST failing, REINTENTAR re-reading
  presence, offline → online → `peer-joined` with remote control unchanged and
  a click on the card still sent, a paused control staying paused, ICE failed →
  placeholder → replacement → an old generation's callback ignored, FINALIZAR
  and a `SYSTEM` close during a cut.
* Mutations: without the evidence (`peer-joined` & co.) 7 tests fail; without
  the `IgnorePointer` the click test fails; without the `GET /devices` in
  REINTENTAR its test fails.

## Tests (Prompt 25)

* `close_remote_session_test`: first close and repetition `200` (one transition,
  no read by id), `endedBy DEVICE` / `SYSTEM` kept, retry after a lost answer,
  a `200` about another session / still live / without `endedAt` not trusted,
  a read by id answering another session, `404` missing / not this
  technician's, `409` live → refused, `409` + `CLOSED` by id (older backend),
  `409` + failed read, timeout / `5xx` / unreadable, `401`, `403` / `400`.
* `remote_session_bloc_test` › *FINALIZAR is final for this console*: lost
  answer confirmed by the retry `200` (no `GET` by id, store emptied), `409`
  live refused and not retried, closed first by `DEVICE` / `SYSTEM`, a `200`
  about another session never confirming (bounded retries, never live again),
  one close per session, F5 with the close pending and the tablet closing
  meanwhile; the Prompt 24 cases (old `GET` answering `ACTIVE`, new
  assistance, `remote-session:closed` during the close, F5, sign in again)
  unchanged.
* `technician_console_session_recovery_test`: lost answer confirmed by the
  `200` with control withdrawn throughout, no new peer connection, no rejoin;
  closed first by the tablet.
* `remote_session_contract_test`: an idempotent `200` with `endedBy DEVICE` /
  `SYSTEM` and the original `endedAt`, parsed as sent; through the real
  repository one `POST` and no `GET`; a `200` for another id followed by
  `GET /remote-sessions/<exact id>`.
* The fake repository models the idempotent close (an already `CLOSED` session
  answers `200` with its original `endedBy` / `endedAt`) instead of the old
  `409`; the tests asserting a `409` for a repeated close were replaced.

## Tests (Prompt 24)

* `session_device_presence_test`: the list answers by `Device.id`, the session's
  copy otherwise.
* `remote_session_widget_test` › *presence in the header*: Offline → Online,
  Online → Offline, another device's event, a `GET /devices` that left before
  the change, Online with remote control paused.
* `close_remote_session_test`: every row of the outcome table, and a retry after
  a lost answer.
* `remote_session_bloc_test` › *FINALIZAR is final for this console*: ended
  before the POST answers, written down before it leaves, one request per
  press, timeout, `500`, lost answer, `409` live / closed, `404`, `401`, an old
  `GET` answering `ACTIVE`, a later read without it, `remote-session:closed`
  during the close, F5, signing in again, a late activation, no new assistance
  while pending, a new one after confirmation.
* `technician_console_session_recovery_test` › *FINALIZAR is irreversible
  locally*: peer and channel closed before the POST, `touch_cancel` and never a
  release, pending commands dropped, timeout, `500`, lost answer, socket
  reconnection, socket down, `remote-session:closed`, an old WebRTC generation,
  a negotiation still being built, F5, a new assistance.
* `pending_remote_session_close_codec_test`, contract and repository tests for
  `GET /remote-sessions/:id`.
* The tests that described the old behaviour (`a close that failed gives it
  back`, `… gives the control back`, `… gives Back and Home back`, `is disabled
  while the close is in flight`) were inverted. With the old behaviour restored
  by mutation (a failed close giving the session back; the session live until
  the POST answers; the header reading the session's copy) the new tests fail.

## Revocation and authoritative closes (Prompt 28)

**Problems found by the audit (WEB Prompt 44 / BACKEND Prompts 37–38).**

1. A technician deactivated by an admin (`PATCH /auth/users/:id`) left the
   console authenticated. The backend closes every `/technicians` socket with
   `io server disconnect`, and Socket.IO **never reconnects on its own after a
   server side close** (`socket_io_client` 3.1.6 destroys the socket and its
   manager). The console showed *reconectando* forever, kept its token and its
   screen, and only left on the next REST `401` — which, without an assistance,
   nothing triggered. Reproduced on the T10A with `main` (2ebe4dd): 30 s after
   the deactivation the console was still on the dashboard, last log line
   `socket disconnected`.
2. A `SYSTEM` close removed the assistance from the screen without a word, and
   a close found by a read (the event lost while the socket was down) looked
   like a connection that dropped.
3. A `remote-session:join` acknowledgement arriving after the session ended was
   still applied by the realtime client: it put the client back in the room of
   a closed session, and could overwrite the membership of a later join.
4. The local ICE queue drain was guarded by a plain `bool`. A drain awaiting a
   relay the backend did not acknowledge kept it `true` after its negotiation
   was released; the next negotiation found the queue "already draining" and
   its candidates were never sent. See [WEBRTC.md](WEBRTC.md#candidate-ordering).

### Temporary disconnection or revocation

A disconnection proves nothing by itself. The console only acts on
**authoritative evidence**, and keeps everything else as a temporary loss:

| What happened | Evidence | What the console does |
|---|---|---|
| Wi-Fi, backend restart, heartbeat, network change (`transport close`, `ping timeout`) | none | control suspended at once; Socket.IO retries; on reconnection: rejoin, authority read, recovery (unchanged) |
| Server closed the socket (`io server disconnect`) | **a hint** | control suspended and room reset at once; `GET /auth/check-status`; reconnect after 1 / 3 / 10 / 30 s (the schedule is given back after 60 s connected) |
| `GET /auth/check-status` → `401` | **authoritative** | signed out: stored token dropped, socket disconnected, WebRTC terminated, remote session cleared |
| `200` without `admin`/`tecnico`, or inactive | **authoritative** | signed out with the "no permissions" notice |
| check-status: network error, timeout, `5xx`, `403` | none | session kept, nothing concluded; the socket is reconnected anyway |
| handshake refused `Unauthorized` | **authoritative** | signed out (unchanged) |
| any REST `401` | **authoritative** | signed out (unchanged) |
| `403` from a REST call | not a revocation | reported in its section; the session stays |
| `remote-session:closed` for the held session | **authoritative** for the session | WebRTC, channel, control, room, recovery released at once; session ended; REST read afterwards |

The reconciliation is bounded: one `GET /auth/check-status` per server side
close (a burst of doubts while one is in flight costs nothing more), and a
reconnection schedule that cannot become a loop. There is no polling: a socket
that stays connected is never re-verified, because the backend closes it when it
revokes.

The peer connection is **not** torn down while a server side close is being
checked: if it was not a revocation, keeping it saves the tablet a new consent.
Nothing can use it meanwhile — control was suspended before anything was
awaited — and if it was a revocation it goes with the sign out, or earlier with
`remote-session:closed`, which the backend emits before closing the sockets.

### The administrative revocation, step by step

What the backend does (`docs/backend/REALTIME.md`, *Technician deactivation*; a
deletion of the account, *User deletion*, is the same revocation, for good):
the live session is closed with `SYSTEM` inside the transaction, then
`remote-session:closed { endedBy: "SYSTEM" }` reaches every tab, then every
`/technicians` socket is closed. From then on REST answers `401` and every
handshake `Unauthorized`.

```text
remote-session:closed (SYSTEM)  -> control off, peer and channel closed, room
                                   reset, recovery cancelled, generation bumped,
                                   session ended ("El servidor finalizó…")
io server disconnect            -> GET /auth/check-status
GET /remote-sessions/current    -> 401 (whichever 401 arrives first signs out)
                                -> login page: why, and what happened to the
                                   assistance
```

| Order / condition | Result |
|---|---|
| `closed` first, then `disconnect` | the assistance ends on the event; the session ends on the first `401` |
| `disconnect` first, `closed` lost | control off at once; the `401` of check-status signs out; WebRTC is terminated with the sign out |
| REST slow | nothing usable meanwhile; the answer decides |
| backend unreachable | the session is kept; the socket retries; the first answer (REST or handshake) decides |
| no assistance | signed out by check-status, with no action of the user |

The login notice says what happened to the assistance the sign out takes off
the screen: *El servidor finalizó la asistencia en curso.*, *La asistencia en
curso se detuvo en esta consola.*, or — FINALIZAR pending — *No se pudo
confirmar el cierre de la asistencia finalizada; se confirmará al volver a
iniciar sesión y no se reanudará.*

**Reactivation** gives nothing back. The old token stays refused; a new login
starts a console from scratch, the old session stays `CLOSED` (a stale answer
listing it would be ignored: its id is remembered as closed), and a new
assistance needs a new request, PERMITIR and a new capture consent.

### SYSTEM close on screen

A close the console did not ask for is said as the backend recorded it, never
as the technician's action and never as a mere lost connection:

```text
endedBy SYSTEM      El servidor finalizó la asistencia. El control remoto y la
                    transmisión se detuvieron.
endedBy DEVICE      La asistencia fue finalizada desde el dispositivo.
endedBy TECHNICIAN  La asistencia fue finalizada por el técnico desde otra consola.
unknown (a read)    La asistencia terminó. El servidor ya no la tiene abierta.
```

Under it, *Finalizada por el sistema a las HH:MM:SS.*: `endedBy` comes from the
event (or the close answer), `endedAt` from one best-effort
`GET /remote-sessions/:id`, which also tells who closed a session found gone by
a read. That read never shows a session as live: only a `CLOSED` answer about
the very session on the notice is used. FINALIZAR keeps *Asistencia
finalizada.*, with the backend's `endedBy` beside it when another actor won the
race. Dismissing the notice, signing out or starting a new assistance clears it.

### FINALIZAR and a revoked token

The guarantees of Prompts 24 and 25 are unchanged: local close first, the
pending close in browser storage, bounded retries, idempotent confirmation,
`endedBy`/`endedAt` as the backend answers, never reactivated. A `401` stops the
retries (the same request would get the same answer) and signs out, but the
pending close is **not** dropped: the login page says so, and after signing in
again the first read either confirms it (the session is gone — a deactivation
already closed it with `SYSTEM`) or asks for the close again with the new token,
which the backend answers idempotently. A concurrent `SYSTEM` close confirms a
pending FINALIZAR; nothing turns it back into a live session.

### Late join acknowledgements

Every `remote-session:join` carries a membership epoch in the realtime client.
Forgetting the room (end of the assistance, sign out, `NOT_JOINED`), losing the
connection (any reason) or sending another join advances it; an ACK that comes
back afterwards resolves as `superseded` and changes no membership — no room, no
offer, no peer connection, no data channel, no session. `SignalingJoinBloc`
checks its pending attempt by **identity**, so the answer of an abandoned join
never answers a new, identical one (a forced rejoin of the same session over the
same socket).

### Seen on the T10A (2026-12-09)

T10A `LSTT10M2026081504`, Android 16. Isolated environment, nothing shared
touched: `remote_control_backend` `main` `7eb1c9d` exported with `git archive`,
its own `node_modules`, on `127.0.0.1:3200` over a **new** disposable embedded
PostgreSQL (port 5440, deleted afterwards); admin from `bootstrap:admin`, a
temporary technician from `POST /auth/register`; a second installation
`com.example.remote_control_device.p28test` ("P28 prueba", `git archive` of
`remote_control_device` `main` `94f2906`, debug, its own enrolment
`181-491-863`) reaching the backend through `adb reverse tcp:3210`; this branch
served by `flutter run -d web-server` on `localhost:5173` in Chrome, through the
device repository's `half_open_relay.js` on `:3300` (control `:3301`). The shared
backend, Neon, tunnels and firewall were not touched; the main app was not
modified. The accessibility toggle, PERMITIR and every capture consent by the
user; ADB for `input`, `screencap`, `svc wifi`, `reverse`, `reconnect`; no
mobile-mcp, no UiAutomation, no `am force-stop`. Web logs timestamped by a hook
in the page; another hook could hold the `43/technicians,…` acknowledgement
frames (G). Times UTC.

| Run | What | Seen |
|---|---|---|
| **A** normal | session `d031809f` | consent; video; Recientes and Atrás confirmed |
| **B** temporary | relay closed every connection and blocked both directions 8 s | `socket disconnected` 10:47:45.311, control off, **no** check-status; reconnected 53.378, rejoined 53.434, *negotiation already in place* (same peer), transmission back 53.447; Recientes/Atrás confirmed |
| **C** revocation, ACTIVE | `PATCH isActive:false` → 200 10:48:37.803 | `closed SYSTEM` .805, peer closed .816, `io server disconnect` .818 → check-status; login page: *Tu sesión expiró o dejó de ser válida… El servidor finalizó la asistencia en curso.* (the `401` of `GET /current` won). Tablet: *El servidor cerró la asistencia…*, still connected. Backend: `d031809f` `CLOSED SYSTEM` 10:48:37.792 |
| **H** reactivation | login while inactive → *Email o contraseña incorrectos.*; reactivated, new login | console back; `GET /current` `null`; `d031809f` still `CLOSED SYSTEM` |
| **D** revocation, no assistance | `PATCH` → 200 10:49:27.219 | `io server disconnect` .220, `user session revoked (tokenRejected)` .228: login page *El servidor cerró tu sesión: tu acceso fue revocado…*, no action of the user. Same run on `main`: still on the dashboard 30 s later |
| **I** new assistance | reactivated, new login, new request | PERMITIR, new capture consent; `f8832ad9` joined, offer, connected 4.2 s later, `ACTIVE`; Recientes/Atrás confirmed |
| **E** SYSTEM | tablet's link to the backend cut (`adb reconnect` after removing the reverse) | backend `DEVICE_ABSENT` 10:56:12; console `closed SYSTEM` .277, peer closed .286; *El servidor finalizó la asistencia…* + *Finalizada por el sistema a las 07:56:12.* (local); still signed in |
| **F** FINALIZAR during recovery | session `28beb90e`; tablet Wi-Fi off + relay connections closed + join ACK held | socket back 10:58:22.101, join sent, ACK held; ICE failed 36.669, recovery 1/4 read REST and could not offer (not joined); FINALIZAR 53.487 → finalized locally .562, close confirmed `TECHNICIAN` .641; ACK released 56.586 → nothing; no offer, no peer, nothing reactivated |
| **G** late ACK | session `2f9b8831`, ACK held from INICIAR | join 10:59:52.344, ACK held; FINALIZAR 59.042, confirmed .088; ACK released 11:00:01.053 (8.7 s, within the 10 s timeout) → `late join acknowledgement ignored`; no offer, no peer |

After the runs: `GET /remote-sessions/current` `null`; the four sessions `CLOSED`
(`SYSTEM`, `SYSTEM`, `TECHNICIAN`, `TECHNICIAN`); the four requests
`COMPLETED`. The test app was uninstalled, the reverse removed, Wi-Fi left on;
backend, relay, PostgreSQL and the debug servers stopped and the database
deleted.

Not reached on the device (covered by tests): a `503`, a timeout or a `403` from
check-status after a server side close, a revocation while the backend is
unreachable, the same session revoked with a FINALIZAR still pending.

### Tests (Prompt 28)

`test/app/console/technician_console_revocation_test.dart` (coordinator, real
BLoCs over fakes), `test/features/auth/session_verification_test.dart`,
`test/features/technician_realtime/data/technician_realtime_client_revocation_test.dart`,
`test/features/technician_realtime/presentation/signaling_join_late_ack_test.dart`,
`test/features/remote_session/presentation/remote_session_ended_by_test.dart`,
`test/features/remote_session/presentation/revocation_widget_test.dart`,
`test/features/webrtc/presentation/webrtc_session_bloc_ice_lifecycle_test.dart`.
They cover the 30 cases of the prompt: normal session, temporary loss,
legitimate reconnection, unreachable backend, `503`, timeout, `401`, `403`,
revocation with and without a session, `closed` before and after `disconnect`,
`closed` lost, `SYSTEM`, FINALIZAR, a pending POST, the idempotent close, late
and previous-session ACKs, old offers and ICE, the drain after every ending,
re-offer after a temporary loss and none after `CLOSED`, reauthentication,
reactivation, a new assistance, two consecutive sessions, duplicated events and
`dispose` while reconnecting. Removing the server side close handling makes 12
of the coordinator tests fail; the old ICE drain fails all 8 of its tests.

## Residual risks

* **The idempotent `200` is trusted only when it names the exact session as
  `CLOSED` with `endedAt`.** Anything else goes to `GET /remote-sessions/:id`,
  so a malformed backend answer costs a read and, at worst, the bounded retry
  schedule — never a wrong confirmation.
* **The `409` read by id is kept for compatibility.** Against the current
  backend it only ever finds the session live (a refusal); it is one extra
  `GET` on a rare path.

* **An answer already on the wire** when the web replaces a negotiation can be
  taken by the new peer connection: neither end can tell answers apart without
  a negotiation id in the signaling contract (`remote_control_backend`). ICE
  then fails and the schedule takes over; bounded, not prevented.
* **Silent replacements during a long consent.** A user who takes more than
  ~2 minutes on Android's dialog makes the console spend its schedule; the
  last negotiation is kept and still connects on consent, but if the backend's
  120 s `CONNECTING` TTL closes the session first, the assistance ends.
* **A tablet that lost its own room** while the web stays joined re-enters it
  and the web receives `remote-session:peer-joined` again. Until Prompt 27 the
  console waited for the answer deadline; it now replaces an offer relayed
  before that arrival at once (see *Fast recovery when the tablet is back*).
  Readiness itself is still idempotent, as the contract asks.
* **Longer outages** than the schedule (~2 min, plus ~20 s per failing attempt)
  end on *No se pudo establecer la conexión remota.* with REINTENTAR CONEXIÓN.
* **No TURN server deployed.** The console and the tablet use one when the backend
  has it (Prompt 37). Until then, networks that never allow UDP between the two
  ends cannot be recovered by any number of offers.
* **An unconfirmed close with the socket up.** Without a way to leave the room,
  the backend's automatic close does not start while this console stays
  connected; the session is closed by the console's own retries, the next
  reconnection or REINTENTAR CIERRE. Locally it is over regardless.
* **The pending-close entry is per browser, not per user.** Another technician
  signing in on the same browser never sees it (ownership-scoped reads never list
  it) and its entry is dropped by their first read; the original technician's
  session, its socket gone, is closed by the backend's grace period.
* **The transmission indicator infers.** The tablet never says it withholds
  its screen; see *Transmission indicator* for what is confirmed, what is
  inferred and the `screen_state` message proposed to `remote_control_device`.
* **Header presence follows the device list.** If `GET /devices` keeps failing
  the header shows the last value that list applied, like the list itself.

* **"Revoked" or "expired" is not told apart.** Both are a `401`; the login
  notice says which evidence arrived first (`GET /current` or check-status),
  not why the backend refused the token.
* **A server side close that is not a revocation** costs one check-status and
  a reconnection 1–30 s later; the peer connection is kept, control returns
  after the usual authority read.
* **Several backend instances.** The backend's revocation barrier is per
  process (`REALTIME.md`, *Limitations*); the console relies only on REST and
  the handshake, which are checked against PostgreSQL everywhere.
* **The pending close of a revoked technician** survives in browser storage
  until that technician — or anyone — signs in on that browser again; the
  deactivation itself already closed the session server side.

## Closing the tab

Not implemented, on purpose:

* `beforeunload` / `pagehide` fire for an F5 too, and an F5 in the middle of an
  assistance is recovered on its own (`GET /remote-sessions/current` on start).
  A close sent there would end every assistance the technician reloads;
* neither event is a guarantee, and `navigator.sendBeacon` cannot carry the
  `Authorization` header `POST /remote-sessions/:id/close` requires;
* the backend already covers it: closing the tab closes the socket, the
  technician stops taking part in the session, and the backend closes it with
  `endedBy: SYSTEM` one grace period (60 s) later, emitting
  `remote-session:closed` to the tablet.

Nothing in the console sends a close on navigation or unload: FINALIZAR is the
only way it closes a session.

## Delivery limits

Socket.IO delivery is best effort and nothing is replayed. What protects the
console from what it missed:

| Missed while | Recovered by |
|---|---|
| the socket was down | the check `GET` on reconnection |
| a `GET` was in flight | the stale flag: the read is made again |
| the event never arrived although connected | the tablet refusing commands `session_not_active` (one `GET` per refused command), a relay or join refused `UNAUTHORIZED`, or the next reconnection |

## When the user has to act

* **REINTENTAR** after the session could not be confirmed — the banner's, or the
  pause notice's once the banner is closed;
* **REINTENTAR CONEXIÓN** after the WebRTC recovery schedule is spent, or to
  try at once while an offer is unanswered (an F5 does the same);
* **on the tablet**, MediaProjection consent, when Android asks for it again;
* **FINALIZAR** remains available throughout, and is the only way the console
  itself closes a session;
* **REINTENTAR CIERRE** once the automatic retries of an unconfirmed close are
  spent (or after a refusal). The assistance is already over in the console.

## Logging

Debug only, identifiers only: `remote session closed <id> endedBy=<value>`,
`remote session read superseded`, `closed remote session ignored in a read <id>`,
`remote session replaced <old> -> <new>`, `webrtc failed <id> (<reason>)`,
`webrtc recovery <n>/<max> planned in <ms> ms <id>`,
`webrtc recovery checking the session <id>`,
`webrtc recovery could not confirm the session <id>`, `webrtc recovery <id>`,
`webrtc recovery budget exhausted <id>`, `answer overdue <id>`,
`webrtc offer unanswered <id>`, `unanswered negotiation replaced <id>`,
`late answer accepted <id>`, `connection retry requested <id>`,
`remote session finalized locally <id>`, `remote session close attempt <n> <id>`,
`remote session close retry <n>/<max> in <ms> ms <id>`,
`remote session close confirmed <id> endedBy=<value>`,
`remote session close refused <id>`,
`remote session close unconfirmed, retries exhausted <id>`,
`remote session finalized here is still live <id>`,
`remote session close confirmed by a read <id>`,
`remote sessions finalized before this page: <count>`,
`transmission <phase>/<cause> <id>`, `device rejoined signaling <id>`,
`offer lost, the device rejoined after it <id>`, `webrtc offer lost <id>`,
`webrtc recovery brought forward <id>`, `lost negotiation replaced <id>`,
`answer to an offer taken for lost <id>`,
`webrtc negotiation established|timed out|ended with its session gen=<n> … <id>`
([WEBRTC_WATCHDOG.md](WEBRTC_WATCHDOG.md#log)). No token, SDP, ICE
candidate, coordinate or text.
