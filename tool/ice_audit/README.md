# ICE audit tooling (WEB Prompt 35)

Test tooling used by `docs/WEBRTC_CONNECTIVITY_AUDIT.md`. **Nothing in `lib/`
imports it, it is not part of `flutter build web`, and it is not a TURN
implementation for the product.** TURN for real deployments is a separate,
later decision (see the audit, *Recommended architecture*).

| File | What |
|---|---|
| `ice_audit_server.js` | Minimal STUN/TURN fixture (Binding, Allocate, Refresh, CreatePermission, ChannelBind, Send/Data, ChannelData; UDP and TCP towards the client, UDP towards the peer) with ephemeral HMAC credentials, plus a loopback-only HTTP server |
| `ice_audit_lib.js` | Browser library: address anonymizer, ICE event recorder, `getStats()` summary (selected candidate pair, candidate types, RTT, bytes, frames), and a probe that wraps `window.RTCPeerConnection` in an already loaded page |
| `harness.html` | Loopback scenarios: two peer connections in one tab, negotiated in the order the two apps use, under different ICE configurations |
| `self_test.js` | `node tool/ice_audit/self_test.js`: drives the fixture as a TURN client on `127.0.0.1` (401 without, with a wrong and with an expired credential; Allocate, permission, Send/Data both ways, Refresh 0; MESSAGE-INTEGRITY of the answers), checks that its log holds no credential, address or port, and checks the anonymizer |

## Safety rules

* Bind the fixture to `127.0.0.1` or to a LAN address of this machine. Never to
  a public interface, never behind a tunnel, never left running.
* The shared secret is random per process (or `ICE_AUDIT_TURN_SECRET`) and is
  never printed. Credentials are minted per scenario with a short TTL and are
  never logged, stored in results or written to documentation.
* Records hold no SDP, no candidate line, no full address, no port, no TURN
  username or credential: addresses become `v4-private#1`, `mdns#2`, ….
* No TLS (`turns:`), no quotas, no rate limits, no abuse protection: it is a
  fixture, and must not be used as a relay for anything else.

## Run

```bash
node tool/ice_audit/ice_audit_server.js --bind <IPv4 of this host> \
  --port 3478 --http-port 3479 --out <results dir>
```

* Loopback scenarios: open `http://127.0.0.1:3479/harness.html?run=all` in
  Chrome (or `?run=s01,s04b`). Each scenario posts an anonymized JSON record
  to the fixture, which writes it to `--out`.
* Console probe (no change to the application): with the technician console
  loaded, and **before** an assistance starts, run in the page

  ```js
  await new Promise((ok) => { const s = document.createElement('script');
    s.src = 'http://127.0.0.1:3479/ice_audit_lib.js'; s.onload = ok;
    document.head.appendChild(s); });
  IceAudit.installProbe();
  ```

  then `await __iceAuditProbe.sample(15)` once connected and
  `await __iceAuditProbe.post('<name>')` to store the record. To force the
  console through the fixture's relay, set an override before the peer
  connection is created:

  ```js
  const c = await (await fetch('http://127.0.0.1:3479/turn-credentials?label=t2')).json();
  __iceAuditProbe.override = { iceTransportPolicy: 'relay',
    iceServers: [{ urls: c.urls[0], username: c.username, credential: c.credential }] };
  ```

  A reload (F5) drops the probe; inject it again before the console
  renegotiates.

Chrome throttles the timers of an occluded window to about one per second.
The harness draws its video and times its waits from workers for that reason;
keep the Chrome window in front anyway when timings matter.
