# WebRTC connectivity audit — ICE, STUN and TURN (WEB Prompt 35)

How ready the current system is to control an Android tablet from a browser
**across the internet**, on different and possibly restrictive networks; what
was measured, what is only analysis, and what has to change.

Date: 2026-12-14. Times are UTC unless said otherwise (the console shows
UTC−3). Inspected at `remote_control_backend` `main` `08c3824`,
`remote_control_device` `main` `fafbf17`, `remote_control_web` `main`
`0dff16a` (WEB Prompt 34 merged). No production code was changed in any
repository; the tooling used is in `tool/ice_audit/`.

**Update (WEB Prompt 36, 2026-12-15).** The gap of T4, s07, s08 and s10 — a
negotiation that stays in ICE `new` without ever failing — is closed in the
console: every negotiation now has a watchdog, 20 s once the answer was taken,
and what runs out of time goes through the existing recovery. Decisions,
measurements and limits in [WEBRTC_WATCHDOG.md](WEBRTC_WATCHDOG.md). The rest of
this document describes the code as it was audited and is left as written; the
passages this supersedes are marked *(Prompt 36)*.

**Update (WEB Prompt 37, 2026-12-15).** Steps 2, 4 and 5 of the plan (section 17)
are done: the backend issues STUN/TURN servers and temporary credentials per
session and participant (BACKEND Prompt 42), and the tablet (DEVICE Prompt 49) and
the console ask for them before every peer connection. Sections 3, 6 and 7 describe
what was there before: the console no longer has a fixed configuration, its model
has credentials and a policy, and it reads `getStats()` for a diagnosis the
technician can open. Relayed connections were measured against coturn over UDP and
TCP. See [ICE_TURN_INTEGRATION.md](ICE_TURN_INTEGRATION.md). Still open: a TURN
server on the internet (step 1), `turns:`, and the end to end runs on different
networks (step 6). Until that server exists, **the table of section 10 stands as it
is in its first column**.

---

## 1. Executive summary

* **Today both clients build their peer connection with `iceServers: []`.**
  No STUN, no TURN, on either end, unless the optional compile-time define
  `WEBRTC_STUN_URL` is given — and then only one STUN URL, never a TURN one.
  Nothing in any of the three repositories knows TURN: no URL, no username,
  no credential, no `iceTransportPolicy`, no backend endpoint.
* **That configuration works where host candidates reach each other**: the
  same LAN. Measured on the T10A: direct `host`↔`host` UDP pair, RTT 3–6 ms,
  ICE connected 0.4 s after the answer, first decoded frame 0.5 s later.
* **It cannot work across the internet.** The console's host candidates are
  mDNS names (Chrome hides its addresses from a page without camera/microphone
  permission) and the tablet announced a single private IPv4 host candidate;
  with no STUN neither side learns a public address. Different home networks,
  CGNAT, mobile carriers and corporate firewalls are therefore **not
  supported** by the current build. This is analysis plus the measured
  candidate set, not a test on two networks (none was available).
* **STUN alone** would add server-reflexive candidates and connect many
  home-to-home cases, but not symmetric NAT on both ends, double NAT/CGNAT in
  many carriers, or networks that block UDP. None of that was tested here; an
  earlier run (WEB Prompt 23) showed that with the browser's UDP blocked every
  peer connection failed after 17–20 s, Google STUN configured or not.
* **TURN is required** for "any topology". The browser stack and the
  *unchanged* Android client already carry a relayed connection: on the T10A,
  forcing the console to `relay` through a local TURN fixture connected over
  UDP **and over TCP to the TURN server**, with the same picture and the same
  ~6 Mbps peaks as the direct path. Both `flutter_webrtc` 1.6.2+hotfix.2
  implementations pass `username`, `credential` and `iceTransportPolicy`
  through (source read for Android; exercised for web).
* **A gap was found that TURN would expose**: when a peer connection ends up
  with *no local candidate at all* (relay-only policy with a rejected or
  unreachable TURN), ICE never leaves `new`. It never reaches `failed`, so the
  console's recovery never starts: on the T10A the console stayed on
  *Recuperando transmisión…* for 87 s until the test ended it. Today this
  cannot happen (host candidates always exist); with TURN it can. *(Prompt 36:
  closed; it now runs out of time after 20 s and is retried. And it could
  happen already: an answer with no candidate behind it also leaves ICE in
  `new`.)*
* **Recommendation**: a TURN service with **ephemeral credentials issued by
  `remote_control_backend` per `RemoteSession` and per participant**, over TLS
  on 443 as well as UDP/TCP 3478; ICE configuration fetched at runtime by both
  clients instead of compiled in; `iceTransportPolicy: all` (direct first,
  relay as fallback); a connecting watchdog and transport diagnostics in the
  console. Order: BACKEND contract → DEVICE and WEB → E2E on real networks.

## 2. Current state

| | Version / commit | WebRTC-relevant |
|---|---|---|
| `remote_control_web` | `main` `0dff16a` | `flutter_webrtc` 1.6.2+hotfix.2 → `dart_webrtc` 1.8.2, `webrtc_interface` 1.5.1; Flutter 3.41.6 |
| `remote_control_device` | `main` `fafbf17` | `flutter_webrtc` 1.6.2+hotfix.2 (Android libwebrtc through the plugin) |
| `remote_control_backend` | `main` `08c3824` | NestJS + Socket.IO 4; relays SDP/ICE, no media, no STUN/TURN |

Roles: the console is always the **offerer**, the tablet the **answerer**
(fixed, so no glare). One `RTCPeerConnection` per negotiation, never reused:
every recovery is a *new* peer connection with a new offer. Media: one
`recvonly` video m-section offered by the console, answered `sendonly` by the
tablet with its MediaProjection track; one ordered SCTP data channel
`control`. Signaling: `/technicians` and `/devices` Socket.IO namespaces,
`remote-session:join`, `webrtc:offer|answer|ice-candidate` with ACKs.

## 3. WEB configuration

| Concern | Where | What it does |
|---|---|---|
| ICE servers source | `lib/core/config/app_config.dart` | `WEBRTC_STUN_URL` (`String.fromEnvironment`, no default). Empty ⇒ no ICE server |
| ICE model | `lib/features/webrtc/domain/entities/webrtc_ice_configuration.dart` | `WebRtcIceServer(urls)` — a single URL, **no username/credential fields**; `isLanOnly` when empty |
| Composition | `lib/app/composition_root.dart` | one `WebRtcIceConfiguration` built **once at start-up** and injected into `WebRtcSessionBloc` |
| Map to the browser | `lib/features/webrtc/data/webrtc_contract.dart` `peerConfiguration` | `{iceServers: [{urls}]}` only. `dart_webrtc` merges its default constraints, so the browser receives `{mandatory: {}, optional: [{DtlsSrtpKeyAgreement: true}], iceServers: []}` (keys confirmed on the live console by the probe) |
| `RTCPeerConnection` | `lib/features/webrtc/data/flutter_webrtc_peer_client.dart` | `createSession` → `rtc.createPeerConnection(map)`; listens to `onIceCandidate`, `onConnectionState`, `onTrack`; **not** `onIceConnectionState`, `onIceGatheringState`, `icecandidateerror` or `getStats()` |
| Offer | same, `createLocalOffer` | `openControlChannel` (`control`, ordered) → `prepareScreenVideoReceiver` (one `recvonly` video transceiver) → `createOffer` + `setLocalDescription`; SDP never edited, never logged |
| Candidates | `mappers/rtc_ice_candidate_mapper.dart` | no filtering by type; outgoing end-of-candidates is never sent (`dart_webrtc` drops the null event); incoming without `sdpMid` is dropped (the web plugin dereferences it) |
| States | `mappers/rtc_state_mapper.dart`, `domain/entities/webrtc_connection_state.dart` | `RTCPeerConnectionState` → `fresh/connecting/connected/disconnected/failed/closed` |
| Orchestration | `presentation/bloc/webrtc_session/webrtc_session_bloc.dart` | generations; local candidates held until the offer relay is ACKed; remote ones held until the answer is applied; answer deadline 30 s (10 s for a recovery offer), informative only; `disconnected` ⇒ *Interrumpido*, nothing torn down; `failed` ⇒ release + `WebRtcFailed` |
| Recovery | `lib/app/console/technician_console_coordinator.dart` | on `WebRtcFailed`, unanswered or lost offer: REST read of the session, then a **new** negotiation; schedule `0, 5, 15, 30 s` (4 attempts), reset when a connection works again, on socket reconnection, new session or REINTENTAR |
| Messages | `remote_session/presentation/widgets/active_assistance_section.dart` | *Se perdió la conexión con el dispositivo. Reintentando...*, *No se pudo establecer la conexión remota.*, *El dispositivo todavía no respondió…*; peer label `conectando/conectado/interrumpido/fallido` |

No ICE restart: `restartIce()` exists in `dart_webrtc` but is not used, and
the tablet would ignore it (section 4). Renegotiation on the same peer
connection does not exist.

## 4. DEVICE configuration

| Concern | Where | What it does |
|---|---|---|
| ICE servers source | `lib/core/config/app_config.dart` | the same `WEBRTC_STUN_URL` define, empty by default |
| ICE model | `lib/features/webrtc/domain/entities/webrtc_ice_configuration.dart` | `WebRtcIceServer(List<String> urls)`, **no credentials, deliberately** ("a shared secret compiled into an APK") |
| Composition | `lib/app/app_dependencies.dart` | built once from `AppConfig`, injected |
| `PeerConnection` | `lib/features/webrtc/data/flutter_webrtc_peer_connection_factory.dart` | `{iceServers: [{urls: [...]}], sdpSemantics: 'unified-plan', enableCpuOveruseDetection: false}`; listens to `onConnectionState`, `onIceCandidate`, `onDataChannel`; no `getStats()` |
| Answer | same + `webrtc_session_bloc.dart` | `setRemoteDescription(offer)` → reuse the offered video transceiver (`setDirection(SendOnly)` + `replaceTrack`) → `createAnswer` → `setLocalDescription` |
| Candidates | same | outgoing `null` normalised to `""` (contract's end-of-candidates); incoming `""` consumed at the adapter; remote candidates queued until the offer is applied (max 128); local ones held until the answer relay is delivered |
| States | `webrtc_session_bloc.dart` `_onConnectionStateChanged` | `disconnected` ⇒ *Interrupted*, nothing closed; `failed`/`closed` ⇒ peer torn down, capture kept (45 s orphan window) for the console's next offer |
| Recovery | `domain/entities/sdp_origin.dart`, `docs/webrtc/PEER_RECOVERY.md` | an offer from a **new** web connection (new SDP `o=` identity) replaces the peer when authority is confirmed; **the same identity with another `sess-version` is ignored** — i.e. an ICE restart from the console (`restartIce()` + new offer on the same connection) would not be answered today |
| Network changes | `features/device/data/realtime/event_channel_network_availability_monitor.dart` | reconnects the **socket** fast; nothing ICE-specific (no continual gathering, no ICE restart) |

## 5. BACKEND signaling

| Concern | Where | What it does |
|---|---|---|
| Gateways | `src/signaling/gateway/technicians.gateway.ts`, `src/devices/gateway/devices.gateway.ts` | the same four inbound events in both namespaces; identity from the handshake token only |
| Relay | `src/signaling/signaling.service.ts` | `relayOffer`, `relayAnswer`, `relayIceCandidate`: DTO validation (whitelist, forbid unknown) → `authorizeRelay` → `stillAuthorized` (synchronous, no `await` before emitting) → emit to the session room of the **other** namespace only, adding `from` |
| Validation | `src/signaling/dto/webrtc-sdp.dto.ts`, `webrtc-ice-candidate.dto.ts` | `sdp` 1–32768 chars; `candidate` ≤ 1024 (empty allowed); `sdpMid` ≤ 64; `sdpMLineIndex` 0–255; `remoteSessionId` UUID. The candidate is never parsed |
| Authorization | same | per message: socket joined to *that* session; session live (`CONNECTING`/`ACTIVE`) and owned by the caller (`technicianId`/`deviceId` in the `WHERE`); identity re-validated in PostgreSQL; revocation barrier |
| ACK | `src/signaling/interfaces/signaling-ack.interface.ts` | `{delivered: true}` or `INVALID_PAYLOAD / NOT_JOINED / UNAUTHORIZED / UNAVAILABLE`; delivered ≠ received; nothing buffered or retried |
| Persistence/logs | same | SDP and candidates are never persisted and never logged |
| Limits | — | no rate limit on `webrtc:*`; Socket.IO's default 1 MB message limit applies (not configured) |
| STUN/TURN | — | none; `CLAUDE.md` states STUN/TURN infrastructure is not part of NestJS and a self-hosted `coturn` may be used later |

Each relayed candidate costs two PostgreSQL reads (session + identity). With
host-only ICE a negotiation relays a handful; with STUN + TURN (UDP, TCP,
TLS per interface) the count grows, still in the tens.

## 6. STUN

1. **Configured servers**: none by default on either end.
2. **Same configuration on both ends**: yes — same define name, same "empty
   means none" rule; it must be given to both builds by hand.
3. **Hardcoded**: no host is hardcoded; the examples in comments name
   `stun.l.google.com:19302`.
4. **Per environment**: only at compile time (`--dart-define`). Changing it
   means rebuilding the web bundle and the APK; it cannot follow the backend
   environment at runtime.
5. **If it does not answer**: measured in the loopback harness (s03): with
   the STUN port closed, gathering completed in ~10–50 ms (the closed port
   answers at once on a LAN) and the connection used host candidates; no
   `icecandidateerror` was observed for STUN. With an unanswered TURN/STUN
   server Chrome waited ~40 s before reporting `701` (s10). An unreachable
   STUN server never blocks a host or relay path that exists.
6. **Fallback servers**: none; the model takes one URL.
7. **Timeouts / recovery**: none of our own; ICE's.
8. **Chrome vs Android**: Chrome obfuscates host candidates as mDNS
   (`*.local`), Android libwebrtc does not. With STUN, Chrome's srflx carries
   a real address, which is the only address of the console a remote tablet
   could use.

Dependency note: public STUN servers (Google's included) have no SLA for
third parties. A TURN deployment provides STUN on the same port, which removes
that dependency.

## 7. TURN

* Searched in the three repositories (code, configuration, `.env.template`,
  docs): no `turn:`/`turns:` URL, no `username`/`credential` for ICE, no
  `iceTransportPolicy`, no relay port, no TLS parameter, no environment
  variable. Only comments stating TURN is absent and must come from the
  backend.
* **Library support** (source read, `flutter_webrtc` 1.6.2+hotfix.2):
  * web: `dart_webrtc` passes the configuration map to `new
    RTCPeerConnection(map.jsify())` untouched — `username`, `credential`,
    `iceTransportPolicy` reach Chrome (exercised in this audit);
  * Android: `MethodCallHandlerImpl.createIceServers` reads `urls` (string or
    list), `username`, `credential`; `parseRTCConfiguration` reads
    `iceTransportPolicy` (`all`, `relay`, `nohost`, `none`), `bundlePolicy`,
    `tcpCandidatePolicy`, `continualGatheringPolicy`,
    `iceCandidatePoolSize`, …
* **What adding TURN needs**: all three repositories (and infrastructure) —
  see section 16.

## 8. ICE candidates

| Type | Meaning | Seen |
|---|---|---|
| `host` | an address of a local interface | console: mDNS names (UDP; TCP host candidates in `getStats()` too); tablet: **one** private IPv4 UDP candidate |
| `srflx` | the public side of the NAT, learned from STUN | loopback only, with the local STUN fixture: a private IPv4 (no NAT on one host) |
| `relay` | an address allocated on a TURN server | loopback and T10A with the TURN fixture: UDP relay; relay reached over UDP or over TCP |
| `prflx` | learned from an incoming connectivity check | not visible from the console in these runs. The tablet cannot resolve the console's mDNS names, so on its side the console almost certainly appears as `prflx`; the tablet's own stats are not observable (section 9) |

The tablet has two global IPv6 addresses on Wi-Fi, yet the console only ever
received its private IPv4 host candidate. The cause was not determined (the
T10A filters application logs below *Error*); the plugin does not disable IPv6.
If the tablet published IPv6 host candidates, two IPv6-capable networks could
connect without STUN — not something to rely on.

When **no usable candidate** exists the outcome depends on which side lacks
them: a side with zero local candidates (relay-only with TURN unusable) stays
in ICE `new` indefinitely (s07, s08, s10, T4); a side with candidates whose
pairs all fail goes to `failed` (WEB Prompt 23: 17–20 s with UDP blocked).

## 9. Selected candidate pair

Chrome, `RTCPeerConnection.getStats()`:

```text
transport.selectedCandidatePairId -> candidate-pair
  state, nominated, currentRoundTripTime, totalRoundTripTime,
  bytesSent/bytesReceived, availableOutgoingBitrate
  localCandidateId  -> local-candidate  (candidateType, protocol,
                                         relayProtocol, url, address*)
  remoteCandidateId -> remote-candidate (candidateType, protocol, address)
inbound-rtp (video): framesReceived/Decoded/Dropped, framesPerSecond,
  packetsLost, jitter, frameWidth/Height, codecId -> codec.mimeType
data-channel: label, state, messagesSent/Received
```

\* the address of an mDNS-obfuscated local host candidate is not exposed.
`dart_webrtc.getStats()` returns all of it as `StatsReport` maps; the app does
not call it today.

Android, `flutter_webrtc` 1.6.2+hotfix.2: `getStats()` returns libwebrtc's
standard stats with the same members (`PeerConnectionObserver.handleStatsReport`
maps every member). The native `onSelectedCandidatePairChanged` event exists
but its Dart callback is **commented out** in the plugin; there is no
`icecandidateerror` either. On Android the selected pair can only be learned
by polling `getStats()`. Not exercised on the tablet (it would need a DEVICE
change).

ICE `connected` is not "picture visible": on the T10A the first decoded frame
came 0.46 s after `connected` on the first negotiation and 0.6–1.0 s after it
on recoveries; with Chrome's window occluded the *painting* can lag by tens of
seconds while frames are already decoded (loopback run 1, and WEB Prompt 34).
`inbound-rtp.framesDecoded` is the dependable signal.

## 10. NAT and networks

| Case | Current build (no STUN/TURN) | With STUN | With TURN (UDP/TCP/TLS) | Evidence |
|---|---|---|---|---|
| A — same LAN | **works** (host↔host) | works | works | **measured** on the T10A (T1, T5) |
| B — two home networks | **fails** (no reachable candidate) | usually works (cone NATs) | works | analysis |
| C — CGNAT on one/both ends | fails | often fails (endpoint-dependent mapping) | works | analysis |
| D — restrictive / symmetric NAT | fails | fails when both are symmetric | works (relay) | analysis; relay path **measured** on a LAN (T2) |
| E — corporate, UDP blocked | fails | fails | works with TURN over TCP/TLS 443, if outbound 443 is allowed and not intercepted | UDP block measured in WEB Prompt 23 (failure); TURN-over-TCP **measured** on a LAN (T3, s05b); TLS not tested |
| F — mobile carrier | fails | often fails (CGNAT, symmetric mappings) | works | analysis — the T10A has no SIM |
| G — network change during an assistance | fails after the change unless the new path is host-reachable | recovers if the new network allows it | recovers through the relay | analysis; the recovery mechanism itself (failure → REST → new peer connection) **measured** (T2–T5, WEB Prompts 23/34) |

Network change in detail (analysis): Android libwebrtc gathers once by default
and the tablet does not ICE-restart, so moving from Wi-Fi to mobile data takes
the current connection to `disconnected` and then `failed` (~7 s and ~17 s on
Chrome in WEB Prompt 34). The console then builds a new peer connection; the
tablet answers from its new network. With host-only ICE that new connection
fails unless both ends share a network again; with TURN it succeeds through
the relay. The 45 s orphan-capture window and the 0/5/15/30 s schedule cover
this; continual gathering plus ICE restart would be faster but needs the
tablet to accept renegotiation (section 4).

No compatibility with CGNAT, symmetric NAT, mobile carriers or restrictive
firewalls is claimed by this audit.

## 11. Reproducible results

### Loopback harness (`tool/ice_audit/harness.html`, run 3)

Two peer connections in one Chrome tab, negotiated exactly like the apps
(holds, transceiver, `control` channel); the stand-in tablet is Chrome
(mDNS host candidates). TURN/STUN: `ice_audit_server.js` bound to the host's
LAN address. Chrome 159 on Windows 11.

| Scenario | Outcome | Console candidates | Selected pair | Notes |
|---|---|---|---|---|
| s01 no ICE servers (current) | connected 16 ms | host (mDNS) | host/udp → host/udp | 24 fps |
| s02 STUN | connected 17 ms | host + srflx | host → host | srflx = host address (no NAT) |
| s03 STUN port closed | connected 13 ms | host | host → host | no candidate error |
| s04 console relay-only (UDP), stand-in host only | **failed** 15 s | relay | — | the stand-in's mDNS candidates get no TURN permission; 1 368 packets dropped without permission by the fixture over the runs |
| s05 same over TCP | **failed** 15 s | relay (TCP to TURN) | — | same reason |
| s04b console relay-only (UDP), stand-in with STUN | connected 87 ms | relay | relay/udp → srflx/udp | 30 fps |
| s05b console relay-only (TCP), stand-in with STUN | connected 91 ms | relay (TCP to TURN) | relay/udp/tcp → srflx/udp | 30 fps |
| s06 both relay-only | connected 147 ms | relay | relay → relay | 30 fps |
| s07 relay-only, wrong credential | **never fails** (45 s) | none | — | `401` ×2; ICE stays `new` |
| s08 relay-only, expired credential | **never fails** (45 s) | none | — | `401`; ICE stays `new` |
| s09 TURN unreachable, policy `all` | connected 34 ms | host | host → host | TURN down does not hurt a direct path |
| s10 TURN unreachable, relay-only | **never fails** (45 s) | none | — | `701` ×2 after ~40 s; ICE stays `new` |
| s11 TURN available, policy `all` | connected 14 ms | host + srflx (run 2: also relay) | host → host | direct is preferred over relay |

In run 3 s11 gathered no relay candidate (no Allocate reached the fixture);
in run 2 it gathered two and still selected host↔host. Cause not determined.

### Physical T10A (T1–T5)

Isolated backend (`08c3824` exported with `git archive`, own `npm ci` +
`nest build`, `127.0.0.1:3200`), disposable PostgreSQL 17.12, temporary
identities; test APK from DEVICE `fafbf17` with `applicationId`
`com.example.remote_control_device.p35test`, no STUN (current default),
reaching the backend through a plain TCP forwarder on the host's LAN address;
console from this worktree on `127.0.0.1:5173`. The probe
(`IceAudit.installProbe`) wrapped `window.RTCPeerConnection` in the console
page; to change the configuration it merged an override and made the current
connection read `failed`, so the console took its **own** recovery path —
REST read, new peer connection, new offer — exactly as in `remote_control_device`
`docs/webrtc/PEER_RECOVERY.md`. DEVICE was never modified.

| | Configuration of the console | Selected pair (console view) | ICE connected | First frame | Video |
|---|---|---|---|---|---|
| T1 | current: `iceServers: []` | host/udp (mDNS) → host/udp private IPv4 | +413 ms after the answer | +460 ms after connected | VP8 1200×1920; still screen ~2 fps, 10–40 kbps; scrolling up to 36 fps, **5.8 Mbps** peak; 0 lost; RTT 3–6 ms |
| T2 | relay-only, TURN **UDP** (fixture) | relay/udp → host/udp private IPv4 | +97 ms; 0.52 s after the failure | +1.04 s | up to 28.8 fps, **5.9 Mbps**, median 2.1 Mbps while scrolling; 0 lost; RTT 4 ms |
| T3 | relay-only, TURN over **TCP** | relay/udp (TCP to TURN) → host/udp | +89 ms; 0.53 s after the failure | +0.60 s | up to 25 fps, **6.0 Mbps**; 0 lost; RTT 4–6 ms |
| T4 | relay-only, **wrong credential** | none: `401` ×2, zero local candidates | **never** — `new` for 87 s | — | console: *Recuperando transmisión… / Esperando pantalla del dispositivo…*; no recovery attempt started |
| T5 | back to `iceServers: []` (attempt 2 of the schedule, +5 s) | host/udp → host/udp | 5.5 s after the failure | +0.76 s | normal |

Throughout: one MediaProjection (no new consent), the `control` channel open
on every connected generation, the remote candidate set always a single
private IPv4 host candidate. The fixture relayed 4.4 MB (T2, 46 s) and
4.2 MB (T3, 27 s) towards the console.

FINALIZAR at 17:25:51: session closed, `Media Projection: null` on the tablet,
test app uninstalled afterwards.

### How to reproduce

`tool/ice_audit/README.md` (fixture, harness, console probe) and
`node tool/ice_audit/self_test.js` (9 checks of the fixture and the
anonymizer).

## 12. Limitations

* Only one network was available: every physical measurement is Case A, and
  the relay measurements are a relay **on the LAN** (RTT ~4 ms). WAN RTT,
  loss, bandwidth estimation behind a relay and TURN over TLS were not
  measured.
* The TURN server used is a minimal fixture written for this audit, not
  coturn or a provider. It validates the clients' behaviour, not a deployment.
* Only the console was forced through the relay; the tablet always used host
  candidates (forcing it needs a DEVICE change). Relay↔relay was only run in
  loopback (s06).
* The tablet's own `getStats()` and logs are not observable (`persist.log.tag=E`,
  no stats call in the app); its candidate types are inferred from the
  console's view.
* The loopback stand-in is Chrome, not Android: its mDNS host candidates
  explain s04/s05; s04b/s05b remove that artefact.
* Chrome throttles the timers of an occluded window; the harness draws and
  waits from workers since run 3, and run 1 was discarded for that reason.
* Video bitrates are those of a scrolling Settings list at 1200×1920 on a LAN;
  other content and WAN bandwidth estimation will differ.

## 13. Security

Verified as they are today (no change made):

* **Authorization before relaying**: every `webrtc:*` message re-checks the
  joined session, its live status, ownership and the identity in PostgreSQL,
  then a synchronous revocation barrier (section 5).
* **Session isolation**: rooms per session per namespace; a socket joins one
  session; both clients drop messages for another session (web: signaling
  client and BLoC; device: bloc).
* **Message validation**: DTO sizes enforced by the backend and mirrored by
  the web client (`SignalingLimits`); unknown properties rejected.
* **Generations**: both BLoCs drop callbacks of replaced peer connections;
  DEVICE identifies offers by SDP origin and refuses repeats and stale ones.
* **Revocation, data channel, video gate, control gate, local consent**:
  unchanged by anything in this audit and not re-tested by it; covered by WEB
  Prompts 23–34 and DEVICE Prompts 40–46. In T2–T5 the tablet reused its
  capture only for recovery offers it accepted, after the user's consent at
  the start; remote control stayed unavailable (the test app's accessibility
  service was not enabled), so the control gate was not exercised.
* SDP, candidates, tokens and credentials are not logged by the three
  applications according to their code (sections 3–5), nor by the audit
  tooling (checked by `self_test.js`).

Risks of introducing TURN, and the answers to require:

| Risk | Requirement |
|---|---|
| Permanent credentials extracted from the web bundle or the APK | never embed TURN credentials; mint **ephemeral** ones in the backend (TURN REST API scheme `username = "<expiry>:<opaque id>"`, `credential = base64(HMAC-SHA1(secret, username))`, as coturn `use-auth-secret`, or a provider's credential API) |
| Credential lifetime vs session length | TTL covering the longest assistance plus margin (refreshes and permissions are authenticated with the same credential); renew by fetching a new configuration on each new negotiation |
| Use by someone who is not in a live session | issue only for a `CONNECTING`/`ACTIVE` session owned by the caller, per participant; never in public responses; `Cache-Control: no-store` |
| Open relay to internal networks (SSRF through TURN) | `denied-peer-ip` for private, loopback and link-local ranges of the TURN host's networks, `no-multicast-peers`, `no-loopback-peers` |
| Bandwidth abuse / cost | per-user and total quotas (`user-quota`, `total-quota`), `max-bps`, allocation lifetime limits, monitoring per username |
| Secret exposure in the backend | secret in the environment/secret store, never logged, rotatable (coturn accepts several `static-auth-secret` during a rotation; providers rotate keys) |
| Revocation of a credential before expiry | coturn's shared-secret scheme cannot revoke a single credential (only rotate the secret): keep TTLs short-ish; some providers offer per-credential revocation |
| Transport encryption | the media is already end-to-end DTLS-SRTP and the data channel DTLS/SCTP: the relay never sees content. Use `turns:` (TLS 443) for firewall traversal, not for confidentiality |
| IP exposure | candidates reveal each end's addresses to the other; `iceTransportPolicy: relay` would hide them at a cost in relay traffic — a possible privacy option, not a default |

TURN credentials authorize **relaying packets**, nothing else: a leaked
credential does not join a session, does not pass signaling authorization and
cannot complete DTLS with either peer.

## 14. Infrastructure alternatives

Prices as published by the providers and found on 2026-12-14 through web
search; verify on the provider's page before budgeting. Nothing was
contracted or deployed.

| Option | Credentials | Transports | Cost model | Operation |
|---|---|---|---|---|
| **coturn, self-hosted** | `use-auth-secret` + `static-auth-secret`: backend mints HMAC credentials, no API call | UDP/TCP 3478, TLS 5349 or 443, DTLS | the VM/bandwidth of the chosen host | we run it: public IP, certificates, relay port range in the firewall, quotas, `denied-peer-ip`, monitoring, updates, scaling and redundancy |
| **Cloudflare Realtime TURN** | backend calls `generate-ice-servers` with a server-side key and a `ttl`; credentials can be revoked | UDP 3478/53, TCP 3478/80, TLS 5349/443 | $0.05/GB egress to the client; first 1 000 GB/month free, shared with the SFU | managed, anycast |
| **Twilio Network Traversal Service** | backend calls the Tokens API, short-lived | UDP/TCP/TLS 443 | $0.40/GB (US/Europe) to $0.80/GB (Sydney, São Paulo), counting bytes sent + received | managed |
| Other managed providers (e.g. Metered) | API-issued | varies | plans not confirmed on the official page during this audit | managed |

Sizing from the measurements: 1 Mbit/s sustained ≈ 0.45 GB/hour. The T10A's
screen produced 10–100 kbit/s when still and 2–6 Mbit/s while scrolling, so a
relayed hour is between a few tens of MB and ~2.7 GB in the worst sustained
case, per relayed direction. What fraction of real assistances will need a
relay is unknown until it is measured (section 15, diagnostics).

Sources: [Cloudflare Realtime pricing](https://developers.cloudflare.com/realtime/pricing/),
[Cloudflare TURN FAQ](https://developers.cloudflare.com/realtime/turn/faq/),
[Cloudflare TURN — generate credentials](https://developers.cloudflare.com/realtime/turn/generate-credentials/),
[Twilio NTS pricing](https://www.twilio.com/en-us/stun-turn/pricing),
[Twilio NTS FAQ](https://www.twilio.com/docs/stun-turn/faq),
[coturn man page (`use-auth-secret`)](https://man.archlinux.org/man/coturn.1.en),
[TURN REST API draft](https://datatracker.ietf.org/doc/draft-uberti-rtcweb-turn-rest/),
[Metered pricing](https://metered.ca/pricing).

## 15. Recommended architecture

```text
technician starts the assistance (REST, unchanged)
  backend validates authorization, creates RemoteSession (unchanged)
console and tablet, before building each peer connection:
  ask the backend for the ICE configuration of THAT session  (new, REST)
    backend: session live + owned by the caller + identity current
    backend: mints {iceServers:[stun, turn udp/tcp, turns 443], ttl}
             credential = HMAC(secret, "<expiry>:<opaque per-session id>")
             or calls the provider's credential API with its server key
  build RTCPeerConnection with it, iceTransportPolicy: all
  negotiate exactly as today (signaling unchanged)
ICE: host / srflx first; relay when no direct path works
TURN relays encrypted packets only; the backend keeps authorization,
sessions, revocation and signaling
```

Decisions behind it:

* **REST, per participant, per session** (for example a `POST` under
  `/remote-sessions/:id/…` for the technician and under
  `/device/remote-sessions/:id/…` for the tablet). It is persistent-state-
  adjacent, recoverable after a reconnection, and authorized exactly like the
  session reads. Returning it in the `remote-session:join` ACK is a possible
  alternative (one round trip less, already session-scoped). **The contract
  must be defined in `remote_control_backend` first**; the names above are
  illustrations, not a contract.
* **Fetched per negotiation**, never compiled in, never persisted, kept in
  memory for that peer connection only; a recovery fetches again (fresh TTL).
* **`iceTransportPolicy: all`**: s09/s11 and T1 show direct paths are chosen
  when they exist; the relay is a fallback, which keeps relay traffic and cost
  for the networks that need it.
* **If TURN is unavailable**: direct paths still work (s09); networks that
  need a relay fail, now visibly (watchdog below) instead of silently. If the
  ICE-configuration request itself fails, the client can still negotiate with
  STUN-only or host-only as today — a degraded mode the console should name.
* **Watchdog** in the console: once the answer is applied, no `connected`
  within N s (≈30 s; failing connections fail in 17–20 s) is a failure for the
  recovery schedule. It closes the gap of T4/s07/s08/s10. *(Prompt 36: done,
  with 20 s after the answer, and covering the offer and the `control` channel
  too.)*
* **Diagnostics** in the console, from `getStats()`: *Directa* / *Relay
  (UDP|TCP|TLS)*, RTT, received bitrate, packet loss, and counts of relay
  errors (`401` credential, `701` unreachable). Never addresses, ports,
  usernames or credentials. Reporting the transport type to the backend (a
  field in the session history) would measure how often a relay is needed.

## 16. Impact per repository

| | Needs | Notes |
|---|---|---|
| **BACKEND** | ICE-configuration endpoint(s) for technician and device; credential minting (coturn HMAC or provider API) with TTL; environment variables (`TURN_URLS`/`STUN_URLS`, secret or provider key, TTL) validated at start-up; authorization identical to session reads; no logging of secrets; tests: ownership, status, revoked identity, other participant's session, expired TTL, no secret in responses beyond the issued credential; `ENDPOINTS.md` + Postman update | optional: a per-socket rate limit for `webrtc:*`; optional: a transport-type field in the history |
| **DEVICE** | fetch the ICE configuration before answering each offer; `WebRtcIceServer` with `username`/`credential` (never logged, never `toString`ed, never stored); keep `iceTransportPolicy: all`; diagnostics by polling `getStats()` (no selected-pair event in the plugin); consider `continualGatheringPolicy` + accepting ICE restart later | answering must not wait forever on the fetch: the console's recovery offer timings (10 s deadline, 45 s orphan window) apply |
| **WEB** | fetch per negotiation; `WebRtcIceConfiguration` per session with credentials (redacted `toString`, never logged); connecting watchdog; transport diagnostics from `getStats()`; messages for "relay unavailable" / "no route"; tests of the configuration map, redaction, watchdog, recovery with a failing fetch | `WebRtcSessionBloc` takes a provider instead of a fixed configuration |
| **Infrastructure** | coturn host (public IP, TLS certificate, ports 3478/udp+tcp, 443 or 5349/tcp, relay range, quotas, `denied-peer-ip`) or a provider account | a decision for the user; nothing was contracted |

Dependencies: BACKEND contract → (DEVICE ∥ WEB) → E2E. The WEB watchdog does
not depend on TURN and can go first.

## 17. Implementation plan

Separate prompts; BACKEND and DEVICE numbers are to be assigned after
checking their branches and merged prompts.

1. **Infrastructure decision** (user): coturn self-hosted or a managed
   provider; domain and certificate for `turns:` 443.
2. **BACKEND**: ICE configuration and ephemeral credentials per
   `RemoteSession` and participant; environment; authorization tests;
   `ENDPOINTS.md`, Postman.
3. **WEB** (may precede 2): connecting watchdog for a negotiation that never
   reaches `connected`, with tests. *(Prompt 36: done.)*
4. **DEVICE**: secure consumption of the per-session ICE configuration;
   diagnostics through `getStats()`.
5. **WEB**: secure consumption of the per-session ICE configuration;
   transport diagnostics in the console.
6. **E2E**: real different networks — two homes, phone hotspot / SIM in the
   tablet, a CGNAT carrier, a UDP-blocking network with `turns:` 443, a
   Wi-Fi → mobile switch during an assistance; record selected pairs, RTT,
   bitrate, relay share and recovery times.
7. Later, optional: ICE restart on the same connection (DEVICE accepting a
   same-origin renegotiation) with continual gathering, for faster network
   changes.

## 18. Risks

* Deploying TURN without the watchdog turns a rejected or unreachable TURN
  under relay-only policy into a silent, endless *Recuperando transmisión…*.
  *(Prompt 36: the console has it. The tablet's side was not examined.)*
* Credentials with a TTL shorter than an assistance: refreshes are rejected
  and the relayed connection drops mid-session.
* A TURN host without `denied-peer-ip` becomes a proxy into its own network.
* Relay cost is driven by screen motion (up to ~6 Mbit/s measured at
  1200×1920); without quotas a long relayed session is expensive.
* Corporate TLS inspection can still break `turns:` 443.
* Two ends with STUN only will look fine in most tests and fail on CGNAT and
  mobile networks in the field.
* The tablet's single IPv4 host candidate (no IPv6 published, cause unknown)
  narrows the direct paths it can offer.
* Configuration drift: today both builds must be given the same define by
  hand; runtime configuration removes that class of error.

## 19. Evidence

* Loopback: harness run 3 (13 scenarios) and run 2 (11 scenarios), anonymized
  JSON records produced by the fixture (`--out`), not committed; tables above.
  Run 1 was discarded (occluded-window timer throttling).
* Physical: console probe records `t1`…`t5` (anonymized: addresses as
  `v4-private#1`, mDNS hidden, no ports, no credentials); fixture log with
  allocation byte counts; tablet `dumpsys media_projection` before and after
  FINALIZAR; `pm list packages` after the uninstall.
* Static: the files listed in sections 3–5 and the `flutter_webrtc`
  1.6.2+hotfix.2 / `dart_webrtc` 1.8.2 sources in the pub cache
  (`factory_impl.dart`, `rtc_peerconnection_impl.dart`,
  `MethodCallHandlerImpl.java`, `PeerConnectionObserver.java`,
  `native/rtc_peerconnection_impl.dart`).
* Earlier runs cited: WEB Prompt 23 (`docs/SESSION_LIFECYCLE.md`, UDP blocked),
  WEB Prompt 34 (`docs/INTEGRATED_E2E_VALIDATION.md`, Wi-Fi cut timings),
  DEVICE `docs/webrtc/PEER_RECOVERY.md`.
* `node tool/ice_audit/self_test.js`: 9/9 checks.

## 20. Suggested next step

Decide the TURN infrastructure (self-hosted coturn or a managed provider)
and, with it, write the BACKEND prompt for per-session ICE configuration with
ephemeral credentials. In parallel, the WEB connecting watchdog can be done
now: it is small, independent of TURN, and removes the only failure mode in
this audit that leaves the technician waiting with no recovery.
