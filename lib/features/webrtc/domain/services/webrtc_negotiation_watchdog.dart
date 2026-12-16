import 'dart:async';

import 'package:equatable/equatable.dart';

import '../../../../core/time/monotonic_clock.dart';
import '../entities/webrtc_connection_state.dart';

/// What a negotiation is waiting for. Each one has its own time, because each
/// one waits for something different.
enum WebRtcNegotiationPhase {
  /// The backend was asked for the ICE servers of this negotiation. Nothing of
  /// WebRTC exists yet.
  configuration,

  /// The peer connection is being created, the offer built and relayed: this
  /// browser and the backend.
  offer,

  /// The tablet has the offer. It answers only once Android's screen sharing
  /// consent was answered, so this is the one phase that waits for a person.
  answer,

  /// The answer was taken: ICE has to find a path and DTLS to secure it.
  transport,

  /// `connected`: the `control` channel has to open.
  channel,

  /// `connected` and `control` open. Nothing is watched from here on, ever.
  established,
}

/// Where a negotiation was stuck when its time ran out. For the log and the
/// tests: the technician is not told.
enum WebRtcStall {
  /// The ICE configuration never came: neither an answer nor a failure.
  configurationPending,

  /// The offer was never created or its relay never answered.
  offerNotRelayed,

  /// ICE is still `new` and this browser gathered no candidate at all: a relay
  /// that refused the credentials or cannot be reached, under a relay-only
  /// policy. It never becomes `failed` by itself.
  noLocalCandidates,

  /// ICE is still `new` although there are local candidates: none of the
  /// tablet's ever paired with them.
  iceNotStarted,

  /// ICE is checking and no pair worked.
  iceChecking,

  /// ICE had a path and lost it before the peers were connected.
  iceInterrupted,

  /// ICE has a path, and the peer connection never became `connected`: DTLS.
  secureTransport,

  /// `connected`, and the `control` channel never opened.
  controlChannel,
}

/// A negotiation that ran out of time, in facts that are safe to log: no
/// address, no candidate, no SDP and no credential, only how many and how long.
final class WebRtcNegotiationTimeout extends Equatable {
  const WebRtcNegotiationTimeout({
    required this.generation,
    required this.attempt,
    required this.phase,
    required this.stall,
    required this.peerState,
    required this.iceState,
    required this.localCandidates,
    required this.remoteCandidates,
    required this.elapsed,
  });

  final int generation;

  /// 1 for the first negotiation since the session last worked.
  final int attempt;

  final WebRtcNegotiationPhase phase;
  final WebRtcStall stall;
  final WebRtcPeerConnectionState peerState;
  final WebRtcIceConnectionState iceState;
  final int localCandidates;
  final int remoteCandidates;

  /// Since the negotiation began, not since the phase did.
  final Duration elapsed;

  @override
  List<Object?> get props => [
    generation,
    attempt,
    phase,
    stall,
    peerState,
    iceState,
    localCandidates,
    remoteCandidates,
    elapsed,
  ];

  @override
  String toString() =>
      'gen=$generation attempt=$attempt phase=${phase.name} '
      'stall=${stall.name} peer=${peerState.name} ice=${iceState.name} '
      'localCandidates=$localCandidates remoteCandidates=$remoteCandidates '
      'after=${elapsed.inMilliseconds}ms';
}

/// Watches one negotiation until it works, so that none can wait for ever.
///
/// ICE does not always end in `failed`. A peer connection left without a single
/// local candidate stays `new` for good, and nothing reports anything: seen on
/// the T10A for 87 s (`docs/WEBRTC_CONNECTIVITY_AUDIT.md`, T4). So the time
/// runs from the moment the negotiation begins, and never depends on a first
/// event that may not come.
///
/// ```text
/// begins                   configuration  configurationTimeout
/// configuration obtained   offer          establishmentTimeout
/// offer relayed            answer         answerDeadline
/// answer taken             transport      establishmentTimeout
/// connected                channel        establishmentTimeout
/// connected + control open established    nothing, ever again
/// ```
///
/// There is **one timer**, for the phase the negotiation is in. It only
/// reports, like every other timer of the application: whoever owns the
/// watchdog decides, in its own event, and asks [isDue] first, so that an
/// expiry overtaken by what happened meanwhile changes nothing.
///
/// Phases only go forward. Once the negotiation worked the watchdog is out of
/// the way: a connection lost afterwards belongs to ICE (`disconnected`, then
/// `failed`) and to the recovery that already handles it. The same for one that
/// was `connected` and lost it before its channel opened: the time stops until
/// it is connected again.
///
/// Availability only. It knows nothing about the session, its status or who may
/// control the tablet, and it never starts anything.
final class WebRtcNegotiationWatchdog {
  WebRtcNegotiationWatchdog({
    required this.generation,
    required this.attempt,
    required Duration configurationTimeout,
    required Duration establishmentTimeout,
    required Duration answerDeadline,
    required void Function(int ticket) onExpired,
    MonotonicClock? clock,
  }) : _establishmentTimeout = establishmentTimeout,
       _answerDeadline = answerDeadline,
       _onExpired = onExpired,
       _clock = clock ?? systemMonotonicClock {
    _startedAt = _clock();
    _arm(configurationTimeout);
  }

  /// The negotiation it belongs to, and no other.
  final int generation;

  /// See [WebRtcNegotiationTimeout.attempt].
  final int attempt;

  final Duration _establishmentTimeout;
  final Duration _answerDeadline;
  final void Function(int ticket) _onExpired;

  /// Only measures, for the log. Nothing is decided on it: the timer decides.
  final MonotonicClock _clock;
  late final Duration _startedAt;

  WebRtcNegotiationPhase _phase = WebRtcNegotiationPhase.configuration;
  WebRtcPeerConnectionState _peerState = WebRtcPeerConnectionState.fresh;
  WebRtcIceConnectionState _iceState = WebRtcIceConnectionState.fresh;
  bool _isChannelOpen = false;
  int _localCandidates = 0;
  int _remoteCandidates = 0;

  Timer? _timer;

  /// Names the time being waited for. Whatever moves the negotiation forward,
  /// or stops the watchdog, takes another one.
  int _ticket = 0;
  bool _isStopped = false;

  WebRtcNegotiationPhase get phase => _phase;

  bool get isEstablished => _phase == WebRtcNegotiationPhase.established;

  /// Whether a time is running right now.
  bool get isRunning => _timer?.isActive ?? false;

  /// How long ago the negotiation began.
  Duration get elapsed => _clock() - _startedAt;

  /// Whether the expiry [ticket] is still about what the negotiation waits for.
  bool isDue(int ticket) => !_isStopped && ticket == _ticket;

  /// The ICE servers are known: the peer connection is made now. It has all its
  /// time, whatever the request took.
  void configurationObtained() {
    if (_phase != WebRtcNegotiationPhase.configuration) return;
    _enter(WebRtcNegotiationPhase.offer, _establishmentTimeout);
  }

  /// The backend relayed the offer: the tablet's turn.
  void offerRelayed() {
    if (_phase != WebRtcNegotiationPhase.offer) return;
    _enter(WebRtcNegotiationPhase.answer, _answerDeadline);
  }

  /// An answer was taken, however late: nobody else is waited for.
  void answerTaken() {
    if (_phase != WebRtcNegotiationPhase.offer &&
        _phase != WebRtcNegotiationPhase.answer) {
      return;
    }
    _enter(WebRtcNegotiationPhase.transport, _establishmentTimeout);
  }

  /// Returns whether the negotiation works from this very moment.
  bool peerConnectionChanged(WebRtcPeerConnectionState state) {
    _peerState = state;
    if (isEstablished || _isStopped) return false;
    switch (state) {
      case WebRtcPeerConnectionState.connected:
        if (_isChannelOpen) return _establish();
        _enter(WebRtcNegotiationPhase.channel, _establishmentTimeout);
        return false;

      case WebRtcPeerConnectionState.disconnected:
        // It was connected: ICE either brings it back or ends it.
        if (_phase == WebRtcNegotiationPhase.channel) _disarm();
        return false;

      case WebRtcPeerConnectionState.fresh ||
          WebRtcPeerConnectionState.connecting ||
          WebRtcPeerConnectionState.failed ||
          WebRtcPeerConnectionState.closed:
        // Not progress, and not a reason to wait any longer. The last two end
        // the negotiation, which is what stops the watchdog.
        return false;
    }
  }

  /// Returns whether the negotiation works from this very moment.
  bool controlChannelChanged(WebRtcDataChannelState state) {
    _isChannelOpen = state == WebRtcDataChannelState.open;
    if (isEstablished || _isStopped || !_isChannelOpen) return false;
    return _peerState == WebRtcPeerConnectionState.connected && _establish();
  }

  /// Only remembered, to say where it was stuck. The peer connection state is
  /// what tells whether the peers can talk: it is ICE and DTLS together.
  void iceConnectionChanged(WebRtcIceConnectionState state) =>
      _iceState = state;

  void localCandidateGathered() => _localCandidates++;

  void remoteCandidateReceived() => _remoteCandidates++;

  /// The negotiation is over, whichever way. Nothing it had planned happens.
  void stop() {
    _isStopped = true;
    _disarm();
  }

  /// What to say about the negotiation, whose time ran out now.
  WebRtcNegotiationTimeout report() => WebRtcNegotiationTimeout(
    generation: generation,
    attempt: attempt,
    phase: _phase,
    stall: _stall,
    peerState: _peerState,
    iceState: _iceState,
    localCandidates: _localCandidates,
    remoteCandidates: _remoteCandidates,
    elapsed: elapsed,
  );

  WebRtcStall get _stall => switch (_phase) {
    WebRtcNegotiationPhase.configuration => WebRtcStall.configurationPending,
    WebRtcNegotiationPhase.offer => WebRtcStall.offerNotRelayed,
    WebRtcNegotiationPhase.channel ||
    WebRtcNegotiationPhase.established => WebRtcStall.controlChannel,
    WebRtcNegotiationPhase.answer ||
    WebRtcNegotiationPhase.transport => switch (_iceState) {
      WebRtcIceConnectionState.fresh =>
        _localCandidates == 0
            ? WebRtcStall.noLocalCandidates
            : WebRtcStall.iceNotStarted,
      WebRtcIceConnectionState.checking => WebRtcStall.iceChecking,
      WebRtcIceConnectionState.connected ||
      WebRtcIceConnectionState.completed => WebRtcStall.secureTransport,
      WebRtcIceConnectionState.disconnected ||
      WebRtcIceConnectionState.failed ||
      WebRtcIceConnectionState.closed => WebRtcStall.iceInterrupted,
    },
  };

  bool _establish() {
    _disarm();
    _phase = WebRtcNegotiationPhase.established;
    return true;
  }

  void _enter(WebRtcNegotiationPhase phase, Duration duration) {
    if (_isStopped) return;
    _phase = phase;
    _arm(duration);
  }

  void _arm(Duration duration) {
    _disarm();
    final ticket = _ticket;
    _timer = Timer(duration, () => _onExpired(ticket));
  }

  void _disarm() {
    _timer?.cancel();
    _timer = null;
    _ticket++;
  }
}
