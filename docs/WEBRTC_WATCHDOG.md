# Establishment watchdog (WEB Prompt 36)

**Update (WEB Prompt 37, 2026-12-15).** A negotiation now begins by asking the
backend for its ICE servers, and that has a phase of its own, `configuration`.
What changed here is marked *(Prompt 37)*; the rest is as it was. See
[ICE_TURN_INTEGRATION.md](ICE_TURN_INTEGRATION.md).

No WebRTC negotiation of the console may wait for ever. This document says what
is watched, for how long, what happens when the time runs out, and how it was
tested.

Code: `lib/features/webrtc/domain/services/webrtc_negotiation_watchdog.dart`
(the watchdog), `WebRtcSessionBloc` (owns one per negotiation and judges its
expiry), `TechnicianConsoleCoordinator` (recovers; unchanged).

---

## The defect

ICE does not always end in `failed`. A peer connection without a single local
candidate — relay-only policy with a TURN that refuses the credentials or cannot
be reached — stays `new` for good: no error, no event. WEB Prompt 35 saw the
console on *Recuperando transmisión…* for 87 s on the T10A, until the test ended
it (`WEBRTC_CONNECTIVITY_AUDIT.md`, T4).

Why nothing noticed: the console had one timer per negotiation, the answer
deadline, and an answer cancelled it. From there on it trusted the browser to
report `connected` or `failed`:

```text
offer relayed      answer deadline (30 s / 10 s)
answer applied     deadline cancelled, NO timer
ICE stays new      no event, WebRtcConnecting for ever
                   no recovery planned, no REINTENTAR offered
```

Reproduced on the previous code, twice: with the BLoC's doubles (ten minutes
later, zero timers, the peer connection open, `canRetryConnection` false) and in
Chrome, below. Two more blocks had the same hole: ICE or DTLS that never finish,
and a peer connection that is `connected` and whose `control` channel never
opens — the session can then never become `ACTIVE`.

**It did not need TURN.** The audit believed ICE could not stay `new` with the
current configuration, because host candidates always exist. It can: an answer
with no candidate behind it — one written for an offer already replaced — leaves
Chrome in `new` with four local candidates of its own (scenario I).

## How recovery worked, and still does

Read before touching anything; none of it changed.

```text
WebRtcSessionBloc        one negotiation at a time, numbered (generation);
                         releases and reports, never retries
  WebRtcFailed             failed / offer not relayed / could not be built
  isAnswerOverdue          no answer in time: said, nothing torn down
  isOfferLost              the tablet re-entered the room after the offer
        |
TechnicianConsoleCoordinator   the only recovery there is
  schedule 0, 5, 15, 30 s      one attempt at a time
  each attempt                 GET /remote-sessions/current first; a failed
                               read spends it
  then one new offer           only if still needed, still live, socket + room
                               + tablet ready
  given back by                a connection that works, a new socket, the tablet
                               back in the room, REINTENTAR, a new session
```

A stalled negotiation becomes a `WebRtcFailed` like any other, with the reason
`establishmentTimedOut`. That is the whole integration: there is no second
coordinator, no second schedule and no second guard.

## States

The installed versions (`flutter_webrtc` 1.6.2+hotfix.2, `dart_webrtc` 1.8.2,
`webrtc_interface` 1.5.1) expose both state machines:

| | States | Used for |
|---|---|---|
| `onConnectionState` | `new`, `connecting`, `connected`, `disconnected`, `failed`, `closed` | every decision: it aggregates ICE and DTLS |
| `onIceConnectionState` | `new`, `checking`, `connected`, `completed`, `disconnected`, `failed`, `closed` (and `Count`, which is not a state and is dropped) | the diagnosis only: where it was stuck |

They do not move together. ICE is `connected` before DTLS finishes; the channel
may be reported `open` a moment before `connected` (seen in Chrome, below). On
Firefox `dart_webrtc` derives the first from the second and maps no `completed`,
so there it only says as much as ICE does.

## What is watched

One watchdog per negotiation, one timer per watchdog. The timer is for the
**phase** the negotiation is in, because each one waits for something different:

```text
               starts when                        has      out of time
configuration  the negotiation begins             10 s     failure (Prompt 37)
offer          the ICE servers are known, before  20 s     failure
               the peer connection exists
answer         the offer was relayed              30 s*    reported, nothing
                                                           torn down
transport      an answer was taken (ICE, DTLS)    20 s     failure
channel        connected, control not open yet    20 s     failure
established    connected + control open           —        never watched again
```

\* 10 s for an offer made by the recovery. This is the answer deadline of
Prompts 24 and 27, with the same times and the same meaning: the watchdog
absorbed its timer instead of adding one next to it.

* **Start.** Before `createPeerConnection`, so that it depends on no event at
  all: `new` for ever runs out of time like anything else. *(Prompt 37: and
  before the request of the ICE servers, so that one that hangs does too.)*
* **The configuration has its own time** *(Prompt 37)*, and the offer starts with
  all of its own when it is there: a slow backend must not leave ICE with what is
  left. The request gives up by itself at 8 s, with a reason; the 10 s are what
  makes sure that the negotiation ends whatever a request does. Out of time here
  is `WebRtcFailed(iceConfigurationUnavailable)` and not a stall: there was no
  connection that could have stalled.
* **Why not one time for the whole attempt.** The tablet answers once Android's
  screen sharing consent was answered: a person reading a dialog. 20 s from the
  offer would close that negotiation under their finger (scenario I: an answer
  25 s later connects normally).
* **No progress, no extension.** `connecting` and `checking` buy no time, and
  neither does a late candidate.
* **Clock.** The timer is the browser's, not affected by changes to the system
  time. Durations in the log come from a `Stopwatch` (`performance.now()`),
  never from `DateTime.now()`, and nothing is decided on them.

### Success

`RTCPeerConnectionState.connected` **and** the `control` channel `open`, in
either order: exactly what the coordinator already calls established, and what
`POST /remote-sessions/:id/activate` requires.

Not part of it, on purpose: the SDP answer (it proves nothing about the path),
the remote track (it exists before ICE finishes) and the first frame or the
picture. Chrome paints late or not at all in a hidden or covered tab, and the
tablet may hold its frames back; neither is a broken connection.

### Why 20 s

`WebRtcSessionBloc.defaultEstablishmentTimeout`, the only place it is defined.
The prompt proposed 15 s. What was measured argues for a little more:

* **The browser's own verdict comes first whenever it has one.** With candidates
  on both ends and no path, Chrome reported `failed` 15 s after the answer in
  loopback (audit, s04 and s05) and 17–20 s after the offer on the T10A with UDP
  blocked. 15 s would race with it, or cut short an ICE still being evaluated.
* **The relay's too.** A `webrtc:offer` waits up to 10 s for its ACK; the
  `offer` phase must outlast it.
* **Far more than a connection needs.** ICE connected 0.4 s after the answer on
  the LAN and 0.1 s through a relay over TCP. Estimated, not measured: a TURN
  over TCP/TLS takes about ten round trips to the first check, 5 s at 500 ms
  each. Candidates are relayed one by one, each costing the backend two reads,
  which can add seconds on a slow database.
* **Far less than the 87 s of the defect**, and well inside the tablet's 45 s
  window to reuse its capture.

It is a local time about one attempt. It is not, and does not touch, the
heartbeat, the backend's grace period and `CONNECTING` TTL, the authority
checks, or any of the tablet's.

## Out of time

```text
timer fires -> an event of the BLoC, judged when it is handled:
  another generation, or the negotiation moved on meanwhile  -> nothing
  phase answer                                               -> isAnswerOverdue
  any other phase
    generation++           whatever the old peer still reports is dropped
    released               peer connection, channel, track, queues, listener
    WebRtcFailed(establishmentTimedOut)
        -> the coordinator plans the next attempt, REST first
```

The peer connection is not reused and ICE is not restarted: the tablet ignores
an ICE restart (audit, section 4), and a new peer connection is how every other
recovery works.

**Once per negotiation.** What was reported before the expiry is handled wins:
each wait has a ticket, and moving to another phase, stopping or a new
generation takes another one. So a connection made at the last instant stands;
`failed` and the timeout in the same instant are one failure; `connected` after
the timeout belongs to a generation nobody listens to.

**A connection that worked is never the watchdog's.** Lost afterwards, it goes
through `disconnected` → `failed` → recovery as always. A connection lost after
`connected` and before its channel opened stops the time too: that loss is
ICE's to judge.

### What ends the watch

The negotiation working; a new generation; `failed` or `closed`; the signaling
room lost while incomplete; FINALIZAR; `remote-session:closed`; a read without
the session; sign out; a revocation; the BLoC closed. All of them go through
`_releaseNegotiation`, the one place that releases a negotiation, or through
`close()`, which stops the timer before awaiting anything.

Fixed on the way: a session that ended while the *previous* peer connection was
still being closed left the replacing negotiation preparing on its own
(`WebRtcPreparing` after `WebRtcIdle`). It now stops there.

## Authority

The watchdog decides availability, never authorization:

* it knows no session status, no token and no user; it only says "this attempt
  is over";
* it never closes the `RemoteSession`, never creates one and never asks the
  tablet for anything. A timeout is local;
* every new offer still needs the session confirmed by REST after the failure,
  the socket, the room and the tablet in it;
* remote control is still `_publishControlAuthority` alone: `ACTIVE`, verified,
  socket up. A connection that comes back gives nothing back by itself;
* the tablet's gates (authority, video, control) are untouched.

## Backoff when nothing ever works

TURN unreachable for good, measured from the loss (scenario E):

```text
+15.8   ICE failed (the loss itself)   attempt 1/4 at once
+36.1   out of time                    attempt 2/4 in 5 s
+61.2   out of time                    attempt 3/4 in 15 s
+96.4   out of time                    attempt 4/4 in 30 s
+146.5  out of time                    schedule spent
```

Four offers in about two minutes, one REST read before each, one peer
connection at a time; then nothing until the technician presses REINTENTAR
CONEXIÓN, the socket or the tablet reconnects, or the session changes. When the
very first connection is the one that stalls there is one offer more: 0, 20, 45,
80 and 130 s, spent at 150 s. The
`RemoteSession` stays `ACTIVE` and FINALIZAR works throughout. A session that was
never `ACTIVE` meets the backend's 120 s `CONNECTING` TTL first, which ends the
assistance (`SYSTEM`).

## What the technician reads

| Situation | Connection line | Over the picture |
|---|---|---|
| first attempt | *Conectando con el dispositivo...* | *Esperando pantalla del dispositivo...* |
| lost after working, retrying | *Se perdió la conexión con el dispositivo. Reintentando...* | *Recuperando transmisión* |
| **an attempt ran out of time**, while waiting for the next one **and during it** | ***No se pudo establecer la conexión de video. Reintentando...*** | *Recuperando transmisión* — the same sentence |
| no answer from the tablet | *El dispositivo todavía no respondió…* | — |
| nothing left to try | *No se pudo establecer la conexión remota.* + REINTENTAR CONEXIÓN | *Transmisión no disponible* |
| tablet offline | — | *Conexión interrumpida* (before any of the above) |
| session closed / revoked | the assistance leaves the screen / login page | — |

The sentence stays until a negotiation works (`WebRtcSessionState.hasStalled`,
`RemoteTransmissionCause.connectionStalled`): going back to "recovering" on each
retry would announce a progress there is not. Nothing technical is shown.

## Log

Debug only. One line per verdict:

```text
webrtc negotiation established gen=6 attempt=2 after=117ms <session>
webrtc negotiation timed out gen=4 attempt=1 phase=transport
  stall=noLocalCandidates peer=fresh ice=fresh localCandidates=0
  remoteCandidates=2 after=20108ms <session>
webrtc negotiation ended with its session gen=4 <session>
webrtc recovery budget exhausted <session>
```

| `stall` | Stuck where |
|---|---|
| `configurationPending` | the ICE servers never came, and no failure either *(Prompt 37)* |
| `offerNotRelayed` | creating the peer connection, the offer or its relay |
| `noLocalCandidates` | ICE `new`, nothing gathered: the relay refused or unreachable |
| `iceNotStarted` | ICE `new` with local candidates |
| `iceChecking` | ICE `checking`, no pair works |
| `iceInterrupted` | ICE had a path and lost it |
| `secureTransport` | ICE connected, DTLS not |
| `controlChannel` | `connected`, channel never open |

`attempt` counts the negotiations since the session last worked. A session that
ends says so in its own words, so a timeout is never mistaken for an authority
close. Never logged: SDP, candidates, addresses, tokens, TURN credentials —
only how many candidates there were. `WebRtcFailed.timeout` carries the same
facts as a typed value.

## Tests

* `webrtc_negotiation_watchdog_test`: the phases, the single timer, success in
  either order, stale expiries, where it was stuck.
* `webrtc_session_bloc_watchdog_test`: production times on a fake clock; every
  block, the last instant, `failed` and the timeout at once, replaced
  generations, every ending in every phase, no timer left, the log.
* `technician_console_watchdog_test`: the whole console but its transports. The
  T4 case, TURN unreachable for good, REST failing, the socket and the tablet
  coming and going, old answers, FINALIZAR / close / sign out / revocation while
  stuck and while an attempt waits, no command without authority.
* `remote_transmission_monitor_test`, `remote_session_widget_test`: the notices.
* With the watchdog disabled after the answer (the previous behaviour) 35 of the
  71 tests of the first three files fail; not cancelling on stop, 30.
* Changed: `webrtc_session_bloc_answer_deadline_test` gives the establishment
  time a day, since it is only about the answer deadline. No test was removed.

## Seen in Chrome (2026-12-15)

Real Chrome 159.0.8154.59 on Windows 11, headless with throwaway profiles, and
**real WebRTC on both ends**: the console of this branch in debug, and a
simulated device (`tool/webrtc_watchdog/`) that speaks the real contract and
answers with its own `RTCPeerConnection`, canvas video and `control` channel.
Isolated backend (`main` `08c3824`, `git archive` + build, `127.0.0.1:3200`)
over a disposable PostgreSQL; temporary identities. The shared backend and Neon
were not touched. The console's `RTCConfiguration` was overridden from outside
with the probe of Prompt 35; D and E use its TURN fixture.

**Before**, on `origin/main` `074f4ab`, the same scenarios B and D:

```text
+12.77  peer connection disconnected
+22.82  failed -> recovery 1/4 -> REST
+23.17  offer relayed   +23.20 answer received   +23.22 applied
        nothing more: 50 s later, when the run ended, still
        "Recuperando transmisión / Esperando pantalla del dispositivo..."
```

**After**:

| | What was done | Seen |
|---|---|---|
| **A** | normal connection | established 2.0 s after the negotiation began (the first one of both browsers; the later ones took 0.1–0.2 s); still one offer and one peer 25 s later |
| **B**, **F** | loss, then relay-only with no relay; connectivity back during the wait | out of time after 20.1 s, `noLocalCandidates`, ICE and peer `new`; stuck peer closed; notice on screen; one read, one offer, connected 0.1–0.2 s after it; Atrás answered on the new channel |
| **C** | the device sends only TEST-NET addresses, one more every 4 s | ICE really `checking` for 20 s, `iceChecking`; the next one connects |
| **D** | TURN that refuses the credentials (`401`); then good ones | out of time after 20.1 s, `noLocalCandidates`; then connected **through the relay** |
| **E** | TURN unreachable for good | the run above; 40 s more without an offer or a read; REINTENTAR CONEXIÓN connects |
| **G** | the device closes the session while it is stuck | peer closed at once, no offer and no timeout in the next 30 s; `endedBy DEVICE` |
| **H** | an admin deactivates the technician while an attempt waits | login page, no offer in the next 30 s, no peer left; `endedBy SYSTEM` |
| **I** | an answer 25 s later; an answer written for a replaced offer | the first connects, no timeout; the second is out of time (`iceNotStarted`) and the next one connects |
| **J** | the console's socket cut while stuck, and again while an attempt waits | released with the socket; the new negotiation has its own 20 s; one offer and one peer, not two |
| **K** | HISTORIAL, PANEL and the device page while it recovers | the time goes on once; recovered while on the device page; the same peer when coming back |
| **L** | FINALIZAR while stuck | every peer closed, one close (`TECHNICIAN`), no offer, read or timeout in the next 40 s |

Simulated and not real: the tablet (Chrome, with its real addresses instead of
mDNS names, as Android does) and the user's taps (CDP mouse events). Covered only
by unit tests: a hidden tab, `connected` without a `control` channel, DTLS that
never finishes, a peer connection that is never created.

How to run them: `tool/webrtc_watchdog/README.md`.

## Limits

* **A very slow path.** A connection that needs more than 20 s after the answer
  is given up on and started again, at most five times. None was seen; if TURN
  over a bad network shows one (the log says `iceChecking` or
  `secureTransport`), the constant is the place to change.
* **Hidden tabs.** Chrome may fire timers up to a minute late in a tab hidden
  for minutes without live WebRTC. The watchdog is then late, never wrong: it
  still acts only on a negotiation that does not work.
* **An answer of a replaced offer** can still be taken by the new one: there is
  no negotiation id in the contract. It costs one attempt (scenario I).
* **No cause is fixed.** It turns an endless wait into a bounded, visible one. A
  network that needs a relay still needs TURN. *(Prompt 37: the console uses it
  when the backend has one.)*
* **The tablet** was not used: both ends were Chrome. Its own watchdogs are out
  of scope here.
