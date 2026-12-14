// ICE audit browser library (WEB Prompt 35). Test tooling only: nothing in
// lib/ imports it and it is not part of the build.
//
// * makeAnonymizer   addresses -> "v4-private#1", "mdns#2", ... (no IP, no port)
// * instrument       records ICE/peer lifecycle events of an RTCPeerConnection
// * summarizeStats   getStats() -> selected candidate pair, candidate types,
//                    RTT, bytes, video frames, data channel
// * installProbe     wraps window.RTCPeerConnection in an already loaded page
//                    (the technician console) to observe the connections it
//                    creates, without changing the application. An optional
//                    override merges extra RTCConfiguration keys (iceServers,
//                    iceTransportPolicy) for controlled experiments.
//
// Never recorded: SDP, candidate lines, full addresses, ports, TURN usernames
// or credentials, ICE ufrag/pwd.
(function () {
  'use strict';
  if (window.IceAudit) return;

  function classify(address) {
    if (!address) return 'none';
    const a = String(address).replace(/^\[|\]$/g, '');
    if (a.endsWith('.local')) return 'mdns';
    if (a.includes(':')) {
      if (/^fe[89ab]/i.test(a)) return 'v6-link-local';
      if (/^f[cd]/i.test(a)) return 'v6-ula';
      if (a === '::1') return 'v6-loopback';
      return 'v6-global';
    }
    if (/^[a-z]/i.test(a)) return 'hostname';
    const [o1, o2] = a.split('.').map(Number);
    if (o1 === 10 || (o1 === 172 && o2 >= 16 && o2 <= 31) || (o1 === 192 && o2 === 168)) {
      return 'v4-private';
    }
    if (o1 === 100 && o2 >= 64 && o2 <= 127) return 'v4-cgnat';
    if (o1 === 127) return 'v4-loopback';
    if (o1 === 169 && o2 === 254) return 'v4-link-local';
    return 'v4-public';
  }

  function makeAnonymizer() {
    const labels = new Map();
    const counts = {};
    const label = (address) => {
      if (!address) return null;
      const key = String(address).replace(/^\[|\]$/g, '');
      if (!labels.has(key)) {
        const cls = classify(key);
        counts[cls] = (counts[cls] || 0) + 1;
        labels.set(key, `${cls}#${counts[cls]}`);
      }
      return labels.get(key);
    };
    const url = (value) => {
      if (!value) return null;
      return String(value).replace(
        /^((?:stuns?|turns?):)(\[[^\]]+\]|[^:?]+)(:\d+)?/i,
        (_, scheme, host) => `${scheme}${label(host)}`,
      );
    };
    return { label, url, classify };
  }

  function candidateInfo(candidate, anon) {
    return {
      type: candidate.type ?? null,
      protocol: candidate.protocol ?? null,
      address: anon.label(candidate.address),
      relayProtocol: candidate.relayProtocol ?? null,
      tcpType: candidate.tcpType ?? null,
      component: candidate.component ?? null,
      sdpMid: candidate.sdpMid ?? null,
    };
  }

  function describeConfig(config, anon) {
    const c = config || {};
    return {
      keys: Object.keys(c).sort(),
      iceServers: (c.iceServers || []).map((server) => ({
        urls: [].concat(server.urls ?? server.url ?? []).map(anon.url),
        hasUsername: Boolean(server.username),
        hasCredential: Boolean(server.credential),
      })),
      iceTransportPolicy: c.iceTransportPolicy ?? 'all (default)',
      bundlePolicy: c.bundlePolicy ?? 'balanced (default)',
      iceCandidatePoolSize: c.iceCandidatePoolSize ?? 0,
    };
  }

  function instrument(pc, who, record, anon) {
    const t = () => Math.round(performance.now() - record.t0);
    const push = (entry) => record.events.push({ t: t(), who, ...entry });
    pc.addEventListener('icegatheringstatechange', () =>
      push({ ev: 'gathering', state: pc.iceGatheringState }),
    );
    pc.addEventListener('iceconnectionstatechange', () =>
      push({ ev: 'ice', state: pc.iceConnectionState }),
    );
    pc.addEventListener('connectionstatechange', () =>
      push({ ev: 'connection', state: pc.connectionState }),
    );
    pc.addEventListener('signalingstatechange', () =>
      push({ ev: 'signaling', state: pc.signalingState }),
    );
    pc.addEventListener('icecandidate', (event) =>
      push(
        event.candidate && event.candidate.candidate
          ? { ev: 'candidate', ...candidateInfo(event.candidate, anon) }
          : { ev: 'candidates-end' },
      ),
    );
    pc.addEventListener('icecandidateerror', (event) =>
      push({
        ev: 'candidate-error',
        errorCode: event.errorCode,
        errorText: event.errorText,
        url: anon.url(event.url),
      }),
    );
    pc.addEventListener('track', (event) => push({ ev: 'track', kind: event.track.kind }));
    pc.addEventListener('datachannel', (event) =>
      push({ ev: 'datachannel', label: event.channel.label }),
    );
  }

  const keyOf = (c, anon) =>
    [c.candidateType, c.protocol, c.relayProtocol, anon.classify(c.address ?? c.ip)]
      .filter(Boolean)
      .join('/');

  async function summarizeStats(pc, anon) {
    const report = await pc.getStats();
    const all = [];
    report.forEach((s) => all.push(s));
    const byId = new Map(all.map((s) => [s.id, s]));
    const ofType = (type) => all.filter((s) => s.type === type);

    const transport = ofType('transport')[0] || null;
    let pair = transport?.selectedCandidatePairId
      ? byId.get(transport.selectedCandidatePairId)
      : null;
    if (!pair) {
      pair = ofType('candidate-pair').find((p) => p.nominated && p.state === 'succeeded') || null;
    }
    const candidate = (id) => {
      const c = id ? byId.get(id) : null;
      if (!c) return null;
      return {
        candidateType: c.candidateType ?? null,
        protocol: c.protocol ?? null,
        relayProtocol: c.relayProtocol ?? null,
        address: anon.label(c.address ?? c.ip),
        networkType: c.networkType ?? null,
        url: anon.url(c.url ?? null),
      };
    };
    const count = (list, key) => {
      const out = {};
      for (const item of list) {
        const k = key(item);
        out[k] = (out[k] || 0) + 1;
      }
      return out;
    };
    const inbound = ofType('inbound-rtp').find((s) => s.kind === 'video') || null;
    const outbound = ofType('outbound-rtp').find((s) => s.kind === 'video') || null;
    const channel = ofType('data-channel')[0] || null;
    const codec = (s) => (s?.codecId ? byId.get(s.codecId)?.mimeType ?? null : null);

    return {
      at: Math.round(performance.now()),
      transport: transport && {
        iceState: transport.iceState ?? null,
        dtlsState: transport.dtlsState ?? null,
        iceRole: transport.iceRole ?? null,
        selectedCandidatePairChanges: transport.selectedCandidatePairChanges ?? null,
        bytesSent: transport.bytesSent ?? null,
        bytesReceived: transport.bytesReceived ?? null,
      },
      selectedPair: pair && {
        state: pair.state,
        nominated: pair.nominated ?? null,
        currentRoundTripTime: pair.currentRoundTripTime ?? null,
        totalRoundTripTime: pair.totalRoundTripTime ?? null,
        responsesReceived: pair.responsesReceived ?? null,
        bytesSent: pair.bytesSent ?? null,
        bytesReceived: pair.bytesReceived ?? null,
        availableOutgoingBitrate: pair.availableOutgoingBitrate ?? null,
        local: candidate(pair.localCandidateId),
        remote: candidate(pair.remoteCandidateId),
      },
      candidatePairStates: count(ofType('candidate-pair'), (p) => p.state),
      localCandidates: count(ofType('local-candidate'), (c) => keyOf(c, anon)),
      remoteCandidates: count(ofType('remote-candidate'), (c) => keyOf(c, anon)),
      inboundVideo: inbound && {
        codec: codec(inbound),
        framesReceived: inbound.framesReceived ?? null,
        framesDecoded: inbound.framesDecoded ?? null,
        framesDropped: inbound.framesDropped ?? null,
        packetsReceived: inbound.packetsReceived ?? null,
        packetsLost: inbound.packetsLost ?? null,
        jitter: inbound.jitter ?? null,
        bytesReceived: inbound.bytesReceived ?? null,
        frameWidth: inbound.frameWidth ?? null,
        frameHeight: inbound.frameHeight ?? null,
        framesPerSecond: inbound.framesPerSecond ?? null,
      },
      outboundVideo: outbound && {
        codec: codec(outbound),
        framesSent: outbound.framesSent ?? null,
        bytesSent: outbound.bytesSent ?? null,
        frameWidth: outbound.frameWidth ?? null,
        frameHeight: outbound.frameHeight ?? null,
        qualityLimitationReason: outbound.qualityLimitationReason ?? null,
      },
      dataChannel: channel && {
        label: channel.label,
        state: channel.state,
        messagesSent: channel.messagesSent ?? null,
        messagesReceived: channel.messagesReceived ?? null,
      },
    };
  }

  /** kbit/s between two summaries, from the selected pair and the video. */
  function rates(previous, current) {
    const seconds = (current.at - previous.at) / 1000;
    if (!(seconds > 0)) return null;
    const kbps = (a, b) => (a == null || b == null ? null : Math.round(((b - a) * 8) / seconds / 1000));
    return {
      seconds: Math.round(seconds * 10) / 10,
      pairReceivedKbps: kbps(previous.selectedPair?.bytesReceived, current.selectedPair?.bytesReceived),
      pairSentKbps: kbps(previous.selectedPair?.bytesSent, current.selectedPair?.bytesSent),
      videoReceivedKbps: kbps(previous.inboundVideo?.bytesReceived, current.inboundVideo?.bytesReceived),
      framesDecodedPerSecond:
        current.inboundVideo && previous.inboundVideo
          ? Math.round(((current.inboundVideo.framesDecoded - previous.inboundVideo.framesDecoded) / seconds) * 10) / 10
          : null,
    };
  }

  /**
   * Observes the peer connections an already loaded page creates.
   *
   * `override` is merged over the page's own RTCConfiguration when set; the
   * page is not told. Credentials in it are kept in memory only and are never
   * part of a record.
   */
  function installProbe({ override = null } = {}) {
    if (window.__iceAuditProbe) return window.__iceAuditProbe;
    const Native = window.RTCPeerConnection;
    const anon = makeAnonymizer();
    const probe = {
      t0: performance.now(),
      wallT0: new Date().toISOString(),
      override,
      anon,
      connections: [],
    };

    function AuditedPeerConnection(config, ...rest) {
      const effective = probe.override ? { ...(config || {}), ...probe.override } : config;
      const pc = new Native(effective, ...rest);
      const record = {
        index: probe.connections.length,
        t0: probe.t0,
        createdAt: Math.round(performance.now() - probe.t0),
        wallCreatedAt: new Date().toISOString(),
        pageConfig: describeConfig(config, anon),
        effectiveConfig: describeConfig(effective, anon),
        events: [],
        firstDecodedFrameAt: null,
        samples: [],
        pc,
      };
      instrument(pc, 'console', record, anon);
      probe.connections.push(record);
      watchFirstFrame(record);
      return pc;
    }
    AuditedPeerConnection.prototype = Native.prototype;
    Object.setPrototypeOf(AuditedPeerConnection, Native);
    window.RTCPeerConnection = AuditedPeerConnection;

    function watchFirstFrame(record) {
      const started = performance.now();
      const tick = async () => {
        const pc = record.pc;
        if (!pc || pc.connectionState === 'closed' || performance.now() - started > 600000) return;
        try {
          const s = await summarizeStats(pc, anon);
          if (s.inboundVideo && s.inboundVideo.framesDecoded > 0) {
            record.firstDecodedFrameAt = Math.round(performance.now() - probe.t0);
            return;
          }
        } catch {
          return;
        }
        setTimeout(tick, 200);
      };
      setTimeout(tick, 200);
    }

    probe.uninstall = () => {
      window.RTCPeerConnection = Native;
    };
    probe.latest = () => probe.connections[probe.connections.length - 1] || null;
    probe.sample = async (count = 10, intervalMs = 1000, index = null) => {
      const record = index == null ? probe.latest() : probe.connections[index];
      if (!record) return null;
      for (let i = 0; i < count; i++) {
        const s = await summarizeStats(record.pc, anon);
        s.at = Math.round(s.at - probe.t0);
        const previous = record.samples[record.samples.length - 1];
        s.rates = previous ? rates(previous, s) : null;
        record.samples.push(s);
        if (i < count - 1) await new Promise((r) => setTimeout(r, intervalMs));
      }
      return record.samples[record.samples.length - 1];
    };
    probe.report = () => ({
      wallT0: probe.wallT0,
      overrideApplied: Boolean(probe.override),
      connections: probe.connections.map(({ pc, t0, ...rest }) => ({
        ...rest,
        finalConnectionState: pc.connectionState,
      })),
    });
    probe.post = async (name, endpoint = 'http://127.0.0.1:3479/results') => {
      const body = JSON.stringify({ name, kind: 'console-probe', ...probe.report() });
      const response = await fetch(endpoint, {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body,
      });
      return response.ok;
    };
    window.__iceAuditProbe = probe;
    return probe;
  }

  window.IceAudit = {
    classify,
    makeAnonymizer,
    candidateInfo,
    describeConfig,
    instrument,
    summarizeStats,
    rates,
    installProbe,
  };
})();
