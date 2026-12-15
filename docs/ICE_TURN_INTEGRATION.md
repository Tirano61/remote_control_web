# ICE, STUN and TURN on the console (WEB Prompt 37)

Where the console gets the ICE servers of each peer connection, what it does
when the backend cannot give them, how long TURN credentials are used, how it
says which way the packets really go, and what was and was not validated.

Contract: [`docs/backend/ENDPOINTS.md`](backend/ENDPOINTS.md), *GET
/remote-sessions/:id/ice-config*, and
[`docs/backend/ICE_TURN_CONFIGURATION.md`](backend/ICE_TURN_CONFIGURATION.md)
(backend Prompt 42, copied from `remote_control_backend` `1bc399e`). The other
end: `docs/ICE_TURN_INTEGRATION.md` of `remote_control_device` (Prompt 49,
`9c566cb`).

## In one paragraph

Before every offer the console asks the backend for the ICE servers of that
session and builds the peer connection with them: STUN, TURN with temporary
credentials, both or none. One request per negotiation, never on a timer. No
configuration, no peer connection: if the backend cannot answer, credentials
issued earlier for the same session are used while they are valid, and otherwise
the negotiation fails and the recovery that already existed tries again. If the
backend *refuses*, nothing is retried: whatever the refusal contradicts is read
again over REST. The answer decides *which servers* and nothing else: who may
see or control the tablet does not know about it.

**Deploy the backend first.** A backend older than its Prompt 42 answers `404`
for this route, and a `404` is not permission to connect without the
configuration: against one of those, this build makes no offer at all.

---

## Where it sits in a negotiation

```text
TechnicianConsoleCoordinator   session live (REST), socket, room, tablet in it;
  │                            a recovery has just read REST
  ▼
WebRtcNegotiationRequested     generation++, the old peer connection released
  │                            WebRtcConfiguring
  ├── GET /remote-sessions/:id/ice-config        watchdog: configuration, 10 s
  ▼
answer arrived
  │  same generation?    no: replaced, room lost, session over, signed out
  │                          -> nothing is created, credentials dropped
  │  a configuration?    no: WebRtcFailed, the coordinator decides
  ▼
RTCPeerConnection(iceServers, iceTransportPolicy)   WebRtcPreparing
  ▼                                               watchdog: offer, 20 s, new
control channel -> video recvonly -> offer -> webrtc:offer -> ...
```

Nothing before it and nothing after it changed: the same single coordinator, the
same transceiver, channel, offer, candidates and signaling. SDP and candidates
carry no credential: TURN authenticates between the browser and the TURN server.

| Piece | File |
|---|---|
| Servers, credentials, policy | `lib/features/webrtc/domain/entities/webrtc_ice_configuration.dart` |
| What was issued, and its validity | `.../entities/issued_ice_configuration.dart` |
| How a request can end | `.../entities/ice_configuration_answer.dart` |
| What a negotiation gets | `.../domain/services/ice_configuration_source.dart` |
| When to ask and to reuse | `.../domain/services/remote_session_ice_configurations.dart` |
| JSON, validated | `lib/features/webrtc/data/models/ice_configuration_dto.dart` |
| HTTP and classification | `.../data/datasources/`, `.../data/repositories/ice_configuration_repository_impl.dart` |
| The map for `flutter_webrtc` | `.../data/webrtc_contract.dart` |
| The negotiation | `.../presentation/bloc/webrtc_session/webrtc_session_bloc.dart` |
| What follows a failure | `lib/app/console/technician_console_coordinator.dart` |
| The selected transport | `.../data/mappers/rtc_transport_stats_mapper.dart`, `.../bloc/webrtc_transport/`, `lib/features/remote_session/presentation/widgets/connection_diagnostics_panel.dart` |

## What is accepted in a `200`

The response is taken whole or refused whole. `IceConfigurationDto` checks:

* `iceServers` is a list of objects, each with a non-empty list of strings in
  `urls`. An empty list is valid: nothing is configured.
* every URL is `stun:`/`stuns:` `host[:port]` or `turn:`/`turns:`
  `host[:port][?transport=udp|tcp]`, the forms the backend accepts in its own
  configuration. One malformed URL makes `new RTCPeerConnection` throw.
* an entry with a TURN URL has a non-empty `username` and `credential`; one with
  only STUN has neither.
* `iceTransportPolicy` is `all` or `relay`; `relay` needs a TURN server.
* `ttlSeconds` is an integer from 1 s to 7 days and `expiresAt` a date, both
  present exactly when there are credentials.

Nothing is converted: `3600.5`, `"3600"` or a numeric username are errors. The
error names the field and its position, never the value. Unknown extra fields are
ignored. They are the rules of `remote_control_device`, so both ends accept and
refuse the same answers.

## Answers

| Answer | Taken as | What happens |
|---|---|---|
| `200`, valid | issued | the peer connection is built with it |
| `200`, anything else | malformed | kept credentials if valid; otherwise the recovery |
| timeout (8 s), no network, `5xx`, `408` | unavailable | the same |
| `429 ICE_CONFIG_RATE_LIMITED` | unavailable | the same, and no request leaves before `retryAfterSeconds` (30 s at most) |
| `401`, or no token | refused | `GET /auth/check-status`: renews the token or signs out. The recovery schedule also runs; its REST read signs out on its own if the token is dead |
| `403` | refused | `GET /auth/check-status` (the console access may be gone) and the session read again |
| `404`, `409`, `400`, other `4xx` | refused | `GET /remote-sessions/current`, once. Gone: the assistance ends. Still there: the failure and REINTENTAR CONEXIÓN |

**One request per negotiation, and no retry of its own.** The tablet repeats a
failed request for 8 s because the console's offer is waiting for it. Nobody
waits for the console: a failed request ends the negotiation, and the next one is
planned by `TechnicianConsoleCoordinator` with its schedule (0, 5, 15, 30 s, REST
first). A second schedule in here would only compete with it. With the endpoint
down for good that is five requests, then nothing until REINTENTAR or a new
situation.

**A refusal is not retried** (but for the `401`): the same question gets the same
answer. It closes nothing by itself either — the read does, if the session is
over. There is no login loop: a `401` costs one `check-status`, and a session
that is good and still gets `401` runs out of attempts.

### A difference with the backend's recommendation

`ICE_TURN_CONFIGURATION.md` suggests negotiating with the built-in configuration
on a `404` with the session live, a `500` or a timeout. Neither client does, on
purpose: connecting without TURN because the backend was busy fails silently on
exactly the networks that need a relay, and a `404` cannot be told from a session
that is not this technician's. The cost is the deployment order above and one
attempt of the recovery per failure.

## Validity and renewal

Four different things:

| | |
|---|---|
| TTL of the credential | until when the TURN server accepts it for a **new** allocation |
| An allocation | a relay already reserved; the browser keeps it alive. coturn does not check the expiry again |
| A new negotiation | another peer connection: the only moment new credentials are used |
| Renewing the configuration | asking again, which is what every negotiation does |

So nothing is renewed by a timer, a connection that works is never torn down
because its credentials expired, and an assistance of 90 minutes makes one
request; if the network drops then, the recovery gets its own credentials.

`ttlSeconds` is counted from just before the request left, so the time it took is
never counted as validity. `expiresAt` is only checked to be a date: this
computer's clock may be wrong. The age is the **longer** of what
`performance.now()` and the wall clock say has passed: the first may stand still
while the computer sleeps, the second may be moved. Whichever is off, the
credentials are taken for older than they are and the backend is asked.

Credentials are kept for one purpose: a later negotiation of the same session
whose request cannot be answered. They are used only if

```text
they were issued for that same remote session
nothing withdrew the authority behind them     forget()
and have more than 2 minutes left              the tablet's margin
the answer was a failure, never a refusal
```

`forget()` is called with every `WebRtcSessionTerminated` — FINALIZAR,
`remote-session:closed`, a read without the session, another session in its place,
sign out, revocation — and when the console closes. The object belongs to one
signed-in console, so another technician never finds anything in it.

## With the watchdog

The request has a phase of its own, `configuration`, before the offer's:

```text
configuration   10 s   the request gives up at 8 s by itself and says why; this
                       makes sure of it
offer           20 s   starts when the configuration is there: a slow backend
answer  30 s / 10 s    takes nothing from the connection
transport       20 s
channel         20 s
```

Out of time in `configuration` is reported as a missing configuration and not as
a stalled connection: there was none. A TURN server that refuses the credentials
or does not answer leaves ICE in `new` with no candidate; that is the
`transport` phase, unchanged (`stall=noLocalCandidates`), and its recovery asks
for new credentials. See [WEBRTC_WATCHDOG.md](WEBRTC_WATCHDOG.md).

## Authority

A configuration is never a reason to do anything:

* it is asked for only after the coordinator decided there is a negotiation to
  make, and a recovery only after REST confirmed the session;
* the endpoint checks the session too, and its `200` is not taken as that check;
* when it arrives, the generation is looked at again, synchronously;
* remote control is `_publishControlAuthority` alone, and the tablet's consent,
  video gate and control gate are the tablet's. None of them reads it.

## Concurrency

One request at a time. Asking again, or anything that ends the negotiation,
abandons the previous one: its HTTP call is aborted and its answer goes nowhere.
A reconnection of the socket while asking makes another request and one peer. A
`peer-joined` while asking changes nothing: the offer that is coming reaches the
tablet that entered.

Two holes were closed on the way. Losing the signaling room was ignored while the
negotiation had no peer connection yet, and closing the BLoC invalidated the
generation only after awaiting: both would have let a late answer create a peer
connection.

## Secrets

`username` and `credential` exist in the response, in
`RemoteSessionIceConfigurations` while the session lives, and in the browser's
peer connection. They have a type of their own, `WebRtcIceCredentials`, which is
deliberately not an `Equatable` (its `props` would hand the raw values to any
generic printer) and whose `toString()` is redacted. They are never in a state,
the log, a widget, storage, a URL or signaling. The hosts are left out of the log
too. What it says:

```text
ice configuration issued: 1 STUN, 2 TURN (udp, tcp), policy all, valid for 3600 s <session>
ice configuration unavailable, retry after 3 s <session>
ice configuration used again, the one issued before is still valid <session>
ice configuration refused (sessionClosed) <session>
```

**They are not hidden from the technician's browser**, which has to use them:
whoever controls it can read them in its memory or its network tools. That is
inherent to WebRTC. What bounds them is their expiry, that they are issued only to
a participant of a live session, and the quotas of the TURN server. They give
access to a relay, not to a tablet. The shared secret of coturn never leaves the
backend.

## `WEBRTC_STUN_URL`

Kept as a development aid, with a narrower meaning. It was the only source of ICE
servers; now it counts in exactly one case: the backend answered `200` with
`iceServers: []`. One server from the backend is enough for it to be ignored — the
two are never mixed — and it never covers for a request that failed or was
refused. It can only be a STUN URL. There is no define for TURN and there must be
none: a credential compiled into a web bundle is not a credential.

## Which way the packets go

*Conexión WebRTC*, under the state of the assistance, closed until somebody opens
it:

```text
Estado            Conectando | Conectado | Recuperando | Error
Transporte        Directo | TURN | Transporte no disponible
Protocolo         UDP | TCP | TLS          how this browser's packets leave
RTT               of the selected pair
Bitrate recibido  between two samples of the same pair
Paquetes perdidos of the video, since the connection exists
Señalización      Conectada | Sin conexión
Video             Con imagen | Esperando la primera imagen | Sin video
Control remoto    Habilitado | No habilitado
```

* The route is the **selected** pair: `transport.selectedCandidatePairId`, or the
  pair Firefox marks as `selected`. Never the candidates that were gathered, nor a
  pair that merely `succeeded`. Not named by the browser: *Transporte no
  disponible*, and it is not guessed.
* *TURN* when either end of the pair is `relay`, so also when the tablet is the
  one that reserved it. With a relay of this browser the protocol is
  `relayProtocol`: `protocol` is the relayed side, always UDP.
* **A relay is not always called `relay`.** With the TURN server behind a NAT the
  tablet sees the relay of this browser at another address, and ICE renames that
  same candidate `prflx`. Only `relayProtocol` still tells where it comes from, and
  it is what is read. The first version of this panel said *Directo* on the T10A
  with every byte going through TURN; no test on one machine had shown it.
* The same from the other side cannot be told: a `prflx` of the **tablet** may be
  its own NAT or its relay behind one. Then the route is not claimed — *Transporte
  no disponible* — and the rest is still shown.
* What the browser does not give is not shown. No address, port, candidate, server
  or credential is read out of the statistics at all.
* The four facts below the numbers are told apart because they fail apart: a
  transport that works proves neither a picture, nor signaling, nor control.
* The browser is asked every 2 s, one question at a time, and only with the panel
  open **and** in front (not from HISTORIAL or FICHA, nor with the tab hidden)
  **and** the connection established. Closing it, losing or replacing the
  connection or ending the assistance stops it and clears what it said.
* Nothing reads it to decide anything.

## What the technician reads

| Situation | Line |
|---|---|
| the backend is being asked | *Obteniendo configuración de conexión...* |
| it could not answer, another attempt planned or under way | *No se pudo obtener la configuración de red. Reintentando conexión...* |
| nothing left to try, or it refused | *No se pudo obtener la configuración de red.* + REINTENTAR CONEXIÓN |
| the connection could not be made | as before; in the panel, *Error. No fue posible establecer el transporte WebRTC.* |
| session over, access revoked | as before: the assistance leaves the screen, or the login page with its reason |

No status code and no reason of a refusal is shown.

---

## Tests

| File | What |
|---|---|
| `test/features/webrtc/data/ice_configuration_contract_test.dart` | the request, every accepted and refused body, every status, the abort, nothing printed |
| `test/features/webrtc/domain/remote_session_ice_configurations_test.dart` | when it asks, the timeout, reuse and its limits, both clocks, `429`, the development STUN |
| `test/features/webrtc/domain/webrtc_negotiation_watchdog_test.dart` | the `configuration` phase |
| `test/features/webrtc/presentation/webrtc_session_bloc_ice_configuration_test.dart` | nothing before the configuration, failures, late answers, its time, secrets |
| `test/app/console/technician_console_ice_configuration_test.dart` | the whole console but its transports: 90 minutes, Wi-Fi, `503`, `429`, `401`, `403`, `404`, `409`, FINALIZAR, revocation, sign out, reconnection, `peer-joined` |
| `test/features/webrtc/data/rtc_transport_stats_mapper_test.dart` | the selected pair, and what is not one |
| `test/features/webrtc/presentation/webrtc_transport_cubit_test.dart` | when the browser is asked, rates, replaced connections |
| `test/features/remote_session/presentation/connection_diagnostics_panel_test.dart` | the panel and the messages in the real console |

Nineteen rules were broken on purpose, one at a time (a late answer that creates a
peer, reuse past the margin or across sessions, a `404` taken for temporary, the
route guessed from the candidates…): the suite fails for each of them.

## Validation

2026-12-15. Five different things, not to be taken for one another:

| | Shown by |
|---|---|
| 1. the configuration was obtained | what the lab saw the backend answer |
| 2. the peer connection was built with it | what the page gave `new RTCPeerConnection` |
| 3. a `relay` candidate was gathered | the browser's events |
| 4. the *selected* pair uses the relay | the browser's `getStats()`, read outside the application |
| 5. video and control travel through it | decoded frames, command acks, bytes at the TURN port |

### In Chrome, against a simulated tablet

Chrome 159.0.8154.59, the console of this branch in debug, an isolated copy of
`remote_control_backend` `1bc399e` on a disposable PostgreSQL, and **coturn
4.19.2** with `use-auth-secret`. `tool/ice_turn/`. The other end is Chrome too,
speaking the real contract and asking for its own `ice-config`.

The backend always sends `iceTransportPolicy: all`, and two ends on one machine
connect directly. To force the relay, the lab rewrote that one field to `relay` in
the answer: the rest, credentials included, is the backend's, and the console
applied it with its production code.

| | What was done | Seen |
|---|---|---|
| **A** | no STUN, no TURN | an empty list, `host` → `host`, video and control |
| **B** | only STUN | one server without credentials, `srflx` gathered, direct |
| **C** | TURN/UDP, relay forced | `relay` over udp selected, RTT 1 ms; 66 frames in 3 s; 241 240 B on the pair, 242 576 B out of the TURN port over UDP |
| **D** | TURN/TCP, relay forced | the same over tcp: 235 303 B and 233 896 B |
| **E** | valid credentials | C and D: coturn asked for authentication (`401`) and took them; the username names this session and the technician's end |
| **F** | one character of the credential changed | coturn `401`, no candidate, out of time after 20.3 s (`noLocalCandidates`); the next one asked again and connected through the relay |
| **G** | a 300 s credential, really waited for | 324 s after it was issued: same peer, same relayed pair, 6 051 frames, nothing asked. Then the tablet's side died: REST, new credentials, relayed again |
| **H** | the endpoint answering `503` three times | nothing created, the notice on screen, recovered on the schedule (0, 5, 15 s) with one offer. Then a `503` in a recovery: the credentials of before, relayed |
| **I** | the technician deactivated after the backend issued and before it arrived | login page; no peer, no offer, no other request; session `SYSTEM` |
| **J** | the session closed by the tablet before the backend saw the request, its realtime notice held back | `409`, the session read again, the assistance over; no offer; still signed in |
| **K** | coturn silent | out of time after 20.2 s, the notice; answering again: relayed, with its own configuration |
| **L** | STUN, TURN/UDP and TURN/TCP, nothing forced | `srflx`, `host`, `relay/udp` and `relay/tcp` gathered, **`host` → `host` selected**; the panel says *Directo* |
| **M**, **N** | both ends only through the relay, TCP | `relay` → `relay`; the panel says *TURN*, *TCP*, RTT, 690 kbit/s, 0 % |
| **O** | HISTORIAL, PANEL, FICHA and back | the browser is not asked meanwhile; the same peer, pair, offer and request |
| **P** | FINALIZAR | peer closed, nothing asked, 0 B through the TURN port afterwards, one close; the endpoint answers `409` |
| **Q** | only the tablet has a relay | the console is direct to it, and the panel says *TURN* |

In each of them the credentials the backend had issued were looked for in the
debug log, the text on screen, `localStorage`, `sessionStorage`, cookies, URLs and
every Socket.IO frame sent: none.

In L the simulated tablet took 2 s to answer. Answered at once, the direct path
worked in about 10 ms and Chrome stopped gathering before it had a relay.

The scenarios A–L of the watchdog (Prompt 36) were run again on this branch:
11 of 11, with the same times. K needed its script corrected: how it goes back to the
assistance depended on which device the list showed first.

### On the T10A

`LSTT10M2026081504`, Android 16. A debug build of `remote_control_device` `9c566cb`
under another application id, installed beside the usual app and activated on the
isolated backend; the console of this branch in a Chrome of its own; the same coturn,
reached by both over the LAN. Neither repository was modified. `tool/ice_turn/tablet.js`.

| | What was done | Seen |
|---|---|---|
| 1 | STUN, TURN/UDP and TURN/TCP, nothing forced | `host`, `srflx`, `relay/udp`, `relay/tcp` gathered; **`host` → `host`**, RTT 4 ms, 1920×1200, 0 lost; session `ACTIVE`; the panel: *Directo*, *UDP* |
| 2 | Inicio, Recientes, a swipe | confirmed by the tablet; the swipe opened its app drawer |
| 3 | the console only through its relay, and the tablet's Wi-Fi off for 8 s | `failed` 10 s after it was lost; REST, `ice-config`, offer: answered in 0.13 s and connected 0.4 s after the negotiation began. **Relayed over UDP**: 64 812 B on the pair in 5 s, 65 852 B out of the TURN port; commands confirmed. One capture, no new consent |
| 4 | the console reloaded (F5) | its own configuration, connected in 0.6 s, capture reused. Scrolling on the tablet from the console: 2 263 412 B on the pair in 8 s, 2 272 328 B out of the TURN port over UDP |
| 5 | the backend restarted, now with TURN/TCP only and a TTL of 300 s | the sockets came back; the peer connection was not touched and nothing was asked for |
| 6 | Wi-Fi off for 8 s again | only `relay/tcp` gathered; **relayed over TCP**: 229 666 B on the pair, 227 920 B out of the TURN port over TCP, 0 over UDP; the panel: *TURN*, *TCP*, 5 ms; commands confirmed |
| 7 | 320 s later, the credential expired | the same peer and pair, 676 frames, nothing asked; Recientes, Atrás and Inicio confirmed after the expiry |
| 8 | Wi-Fi off for 8 s with the credential expired | REST, **new credentials**, relayed over TCP again in 0.4 s; commands confirmed |
| 9 | the technician deactivated during the assistance | MediaProjection gone in the first reading after it (0.2 s); peer closed; login page with its notice; `CLOSED` by `SYSTEM`; nothing asked or offered afterwards |
| 10 | another assistance, relayed over UDP, and FINALIZAR | capture gone in 0.5 s, peer closed, one close, `CLOSED` by `TECHNICIAN`, 0 B through the TURN port in the next 10 s |

There was never more than one peer connection open, and always exactly one
`ice-config` per offer. The usernames and credentials the backend issued, and the
shared secret, were looked for in the console's log, screen, storage, URLs and signaling: none.

In 3, 6, 7, 8 and 10 the selected pair reads `prflx` (`relayProtocol` udp or tcp) →
`host`: coturn runs behind the NAT of a WSL distro, and the tablet saw the relay at the
address of this machine. That is how the wrong *Directo* was found (above); from step 4
on the console ran the corrected version.

The user enabled the accessibility service, pressed PERMITIR and accepted Android's
dialog, once per assistance. Nothing of that was automated. A first assistance ended by
itself before it connected: the dialog was not answered within the 120 s the backend
gives a `CONNECTING` session; for the next ones the isolated backend was given more
(`REMOTE_SESSION_CONNECTING_TTL_MS`). The test app was uninstalled afterwards; the usual
one was not touched.

## Limitations

* **No public TURN server exists.** Everything was measured on one LAN. Two
  networks, carrier NAT or a firewall that blocks UDP were not tested.
* **`turns:`** is accepted, passed on and shown as *TLS*. It was not exercised.
* **The backend has to be deployed first**; see the top.
* **A credential that was issued cannot be taken back.** After a revocation the
  TURN server accepts it until it expires. The tablet's side is closed by the
  mechanisms that already existed.
* A relayed connection was seen to outlive its credential on coturn 4.19.2.
  Another server may check the expiry on every refresh; the connection would then
  fail and recover with new ones.
* If TURN is switched on in the backend during an assistance, the console learns it
  at the next negotiation, not before.
* An answer issued to a technician who then signs in as somebody else in another
  tab is not told apart by the token; it is for a session id that is not the new
  one's, and the backend refuses anything else about it.
* The packet loss is that of the video received. What the tablet misses is not
  known to the console.
* The route is *Transporte no disponible* when the tablet is seen at an address it did
  not announce: a symmetric NAT on its side, or its relay behind one. Whether the
  browser renames a relay of its own is only known through `relayProtocol`, which
  Chrome gives for it; a browser that does not would show that relay as *Directo*.
