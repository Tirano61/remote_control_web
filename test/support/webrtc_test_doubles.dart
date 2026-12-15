import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:remote_control_web/features/remote_control/domain/entities/remote_control_ack.dart';
import 'package:remote_control_web/features/remote_control/domain/entities/remote_control_command.dart';
import 'package:remote_control_web/features/signaling/domain/client/technician_signaling_client.dart';
import 'package:remote_control_web/features/signaling/domain/entities/remote_signaling_message.dart';
import 'package:remote_control_web/features/signaling/domain/entities/signaling_relay_result.dart';
import 'package:remote_control_web/features/signaling/domain/entities/webrtc_ice_candidate.dart';
import 'package:remote_control_web/features/signaling/domain/entities/webrtc_session_description.dart';
import 'package:remote_control_web/features/webrtc/domain/client/webrtc_peer_client.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/remote_video_track.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_ice_configuration.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_peer_event.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_transport_sample.dart';
import 'package:remote_control_web/features/webrtc/presentation/remote_screen/remote_video_renderer.dart';

/// Scripted [WebRtcPeerClient].
///
/// No browser and no `flutter_webrtc`: the test decides when a peer connection
/// is created, what the offer looks like, when a candidate is gathered and
/// which state the connection reports. That is what lets the whole negotiation
/// be exercised on the Dart VM.
class FakeWebRtcPeerClient implements WebRtcPeerClient {
  final List<FakeWebRtcPeerSession> sessions = [];

  /// Configurations `createSession` was called with, in order.
  final List<WebRtcIceConfiguration> configurations = [];

  /// Thrown by the next `createSession`, when set.
  Object? createError;

  /// Keeps a creation in flight so the test can interleave something with it.
  Future<void>? createGate;

  /// Every session created from now on behaves like a tablet whose application
  /// predates touch sessions: see [FakeWebRtcPeerSession.refusesTouchSessions].
  bool tabletRefusesTouchSessions = false;

  FakeWebRtcPeerSession get last => sessions.last;

  @override
  Future<WebRtcPeerSession> createSession({
    required String remoteSessionId,
    required WebRtcIceConfiguration configuration,
  }) async {
    configurations.add(configuration);
    final gate = createGate;
    if (gate != null) await gate;
    final error = createError;
    if (error != null) throw error;
    final session = FakeWebRtcPeerSession(remoteSessionId)
      ..refusesTouchSessions = tabletRefusesTouchSessions;
    sessions.add(session);
    return session;
  }
}

/// Scripted [WebRtcPeerSession]: one negotiation, fully driven by the test.
class FakeWebRtcPeerSession implements WebRtcPeerSession {
  FakeWebRtcPeerSession(this.remoteSessionId);

  @override
  final String remoteSessionId;

  final StreamController<WebRtcPeerEvent> _events =
      StreamController<WebRtcPeerEvent>.broadcast();

  /// SDP the created offer carries. Never a real one: nothing parses it here.
  String offerSdp = 'v=0\r\no=- 1 2 IN IP4 127.0.0.1\r\n';

  int openControlChannelCount = 0;
  int prepareScreenVideoReceiverCount = 0;
  int createOfferCount = 0;
  int closeCount = 0;

  /// Every call this session received, in order.
  final List<String> calls = [];

  final List<WebRtcAnswer> appliedAnswers = [];
  final List<WebRtcIceCandidate> addedIceCandidates = [];

  Object? createOfferError;
  Object? applyAnswerError;
  Object? addIceCandidateError;

  /// Keeps `addRemoteIceCandidate` in flight until the test completes it.
  Future<void>? addIceCandidateGate;

  /// Keeps [close] in flight, as a browser that takes its time would.
  Future<void>? closeGate;

  /// Every command handed to the `control` channel, in order.
  final List<RemoteControlCommand> sentRemoteControlCommands = [];

  /// What the channel answers when asked to send.
  bool acceptsRemoteControlCommands = true;

  /// A tablet that does not know `touch_*`: it answers each of them
  /// `unsupported_command` and runs none. They are kept apart, in
  /// [refusedTouchMessages], so that [sentRemoteControlCommands] holds what such
  /// a tablet would actually run.
  bool refusesTouchSessions = false;

  /// The touch messages a tablet that [refusesTouchSessions] answered.
  final List<RemoteControlCommand> refusedTouchMessages = [];

  bool get isClosed => closeCount > 0;

  /// What the browser's statistics say, and how often they were asked for.
  WebRtcTransportSample? transportSample;
  int sampleTransportCount = 0;

  /// Keeps `sampleTransport` in flight until the test completes it.
  Future<void>? sampleTransportGate;

  @override
  Future<WebRtcTransportSample?> sampleTransport() async {
    sampleTransportCount++;
    final gate = sampleTransportGate;
    if (gate != null) await gate;
    return transportSample;
  }

  /// Whether somebody still listens to this peer connection.
  bool get hasListener => _events.hasListener;

  @override
  Stream<WebRtcPeerEvent> get events => _events.stream;

  @override
  Future<void> openControlChannel() async {
    openControlChannelCount++;
    calls.add('channel');
  }

  @override
  Future<void> prepareScreenVideoReceiver() async {
    prepareScreenVideoReceiverCount++;
    calls.add('video');
  }

  @override
  Future<WebRtcOffer> createLocalOffer() async {
    createOfferCount++;
    calls.add('offer');
    final error = createOfferError;
    if (error != null) throw error;
    return WebRtcOffer(remoteSessionId: remoteSessionId, sdp: offerSdp);
  }

  @override
  Future<void> applyRemoteAnswer(WebRtcAnswer answer) async {
    calls.add('answer');
    final error = applyAnswerError;
    if (error != null) throw error;
    appliedAnswers.add(answer);
  }

  @override
  Future<void> addRemoteIceCandidate(WebRtcIceCandidate candidate) async {
    calls.add('candidate');
    final gate = addIceCandidateGate;
    if (gate != null) await gate;
    final error = addIceCandidateError;
    if (error != null) throw error;
    addedIceCandidates.add(candidate);
  }

  @override
  Future<bool> sendRemoteControlCommand(RemoteControlCommand command) async {
    if (!acceptsRemoteControlCommands) return false;
    if (refusesTouchSessions && command.kind.isTouchMessage) {
      refusedTouchMessages.add(command);
      scheduleMicrotask(
        () => emitRemoteControlAck(
          command.id,
          error: RemoteControlError.unsupportedCommand,
        ),
      );
      return true;
    }
    sentRemoteControlCommands.add(command);
    return true;
  }

  @override
  Future<void> close() async {
    closeCount++;
    calls.add('close');
    // Not awaited: under fake_async the done future of a broadcast controller
    // whose last listener was cancelled never completes, which would freeze a
    // release that a real event loop completes at once.
    if (!_events.isClosed) unawaited(_events.close());
    final gate = closeGate;
    if (gate != null) await gate;
  }

  // --- test helpers -------------------------------------------------------

  void emitLocalCandidate(String candidate, {String sdpMid = '0'}) => _emit(
    LocalIceCandidateGathered(
      WebRtcIceCandidate(
        remoteSessionId: remoteSessionId,
        candidate: candidate,
        sdpMid: sdpMid,
        sdpMLineIndex: 0,
      ),
    ),
  );

  void emitPeerState(WebRtcPeerConnectionState state) =>
      _emit(PeerConnectionStateChanged(state));

  void emitIceState(WebRtcIceConnectionState state) =>
      _emit(IceConnectionStateChanged(state));

  void emitControlChannelState(WebRtcDataChannelState state) =>
      _emit(ControlChannelStateChanged(state));

  void emitRemoteControlAck(String commandId, {RemoteControlError? error}) =>
      _emit(
        RemoteControlAckReceived(
          RemoteControlAck(commandId: commandId, error: error),
        ),
      );

  /// Returns the handle, so identity can be asserted further up.
  FakeRemoteVideoTrack emitRemoteVideoTrack([String id = 'remote-screen-0']) {
    final track = FakeRemoteVideoTrack(id);
    _emit(RemoteVideoTrackAvailable(track));
    return track;
  }

  void _emit(WebRtcPeerEvent event) {
    if (_events.isClosed) return;
    _events.add(event);
  }
}

/// An opaque remote video track. There is nothing to simulate: above the data
/// layer a track is an identity and nothing else.
class FakeRemoteVideoTrack implements RemoteVideoTrack {
  const FakeRemoteVideoTrack(this.id);

  @override
  final String id;
}

/// Hands out [FakeRemoteVideoRenderer]s and keeps every one it created, so a
/// test can tell "the same renderer" from "a new one".
class FakeRemoteVideoRendererFactory {
  final List<FakeRemoteVideoRenderer> created = [];

  FakeRemoteVideoRenderer get last => created.last;

  RemoteVideoRenderer create() {
    final renderer = FakeRemoteVideoRenderer();
    created.add(renderer);
    return renderer;
  }
}

/// Scripted [RemoteVideoRenderer]: no browser, no frames.
///
/// It records the lifecycle it was driven through, and its view is an empty
/// box whose key names the track on screen — which is all a widget test can
/// meaningfully look at.
class FakeRemoteVideoRenderer extends ChangeNotifier
    implements RemoteVideoRenderer {
  int initializeCount = 0;
  int detachCount = 0;
  int disposeCount = 0;

  /// Every track [attach] was given, in order.
  final List<RemoteVideoTrack> attachedTracks = [];

  RemoteVideoTrack? _track;
  double? _videoAspectRatio;
  bool _isDisposed = false;

  bool get isDisposed => _isDisposed;

  @override
  Future<void> initialize() async => initializeCount++;

  @override
  Future<RemoteVideoAttachResult> attach(RemoteVideoTrack track) async {
    if (_isDisposed) return RemoteVideoAttachResult.disposed;
    attachedTracks.add(track);
    _track = track;
    notifyListeners();
    return RemoteVideoAttachResult.attached;
  }

  @override
  Future<void> detach() async {
    detachCount++;
    if (_isDisposed || _track == null) return;
    _track = null;
    notifyListeners();
  }

  @override
  Future<void> dispose() async {
    disposeCount++;
    if (_isDisposed) return;
    _isDisposed = true;
    _track = null;
    super.dispose();
  }

  @override
  RemoteVideoTrack? get track => _track;

  @override
  bool get isDisplaying => !_isDisposed && _track != null;

  @override
  double? get aspectRatio => isDisplaying ? _videoAspectRatio : null;

  @override
  Widget buildView(BuildContext context) =>
      SizedBox.expand(key: Key('fake_remote_video_${_track?.id}'));

  /// What the first decoded frames (or a rotation) would report.
  void reportVideoAspectRatio(double aspectRatio) {
    _videoAspectRatio = aspectRatio;
    if (!_isDisposed) notifyListeners();
  }

  /// A new geometry the surface has not been rebuilt for yet, which is the only
  /// way bands exist inside a surface shaped after the video.
  void changeVideoAspectRatioWithoutNotifying(double aspectRatio) {
    _videoAspectRatio = aspectRatio;
  }
}

/// Scripted [TechnicianSignalingClient].
///
/// It records what was relayed and in which order — which is the whole point
/// of the ICE queue tests — and lets the test decide what the backend
/// acknowledged.
class FakeTechnicianSignalingClient implements TechnicianSignalingClient {
  final StreamController<RemoteSignalingMessage> _incomingController =
      StreamController<RemoteSignalingMessage>.broadcast();
  final StreamController<SignalingRelayRefused> _refusalController =
      StreamController<SignalingRelayRefused>.broadcast();

  @override
  String? joinedRemoteSessionId;

  final List<WebRtcOffer> sentOffers = [];
  final List<WebRtcAnswer> sentAnswers = [];
  final List<WebRtcIceCandidate> sentIceCandidates = [];

  /// Every relay in one list, so ordering across kinds can be asserted.
  final List<String> relayLog = [];

  /// Answers of the next relays. Delivered unless a test says otherwise.
  SignalingRelayResult? offerResult;
  SignalingRelayResult? iceCandidateResult;

  /// Keeps the offer relay in flight so the test can interleave candidates.
  Future<void>? offerGate;

  /// Keeps every candidate relay in flight — a backend that does not
  /// acknowledge — until the test completes it.
  Future<void>? iceCandidateGate;

  @override
  Stream<RemoteSignalingMessage> get incoming => _incomingController.stream;

  @override
  Stream<SignalingRelayRefused> get relayRefusals => _refusalController.stream;

  @override
  Future<SignalingRelayResult> sendOffer(WebRtcOffer offer) async {
    sentOffers.add(offer);
    relayLog.add('offer');
    final gate = offerGate;
    if (gate != null) await gate;
    return offerResult ?? SignalingRelayDelivered(offer.remoteSessionId);
  }

  @override
  Future<SignalingRelayResult> sendAnswer(WebRtcAnswer answer) async {
    sentAnswers.add(answer);
    relayLog.add('answer');
    return SignalingRelayDelivered(answer.remoteSessionId);
  }

  @override
  Future<SignalingRelayResult> sendIceCandidate(
    WebRtcIceCandidate candidate,
  ) async {
    sentIceCandidates.add(candidate);
    relayLog.add('ice:${candidate.candidate}');
    final gate = iceCandidateGate;
    if (gate != null) await gate;
    return iceCandidateResult ??
        SignalingRelayDelivered(candidate.remoteSessionId);
  }

  @override
  Future<void> dispose() async {
    await _incomingController.close();
    await _refusalController.close();
  }

  // --- test helpers -------------------------------------------------------

  /// A `webrtc:*` message the backend relayed to this technician.
  void emitIncoming(RemoteSignalingMessage message) {
    if (_incomingController.isClosed) return;
    _incomingController.add(message);
  }

  void emitAnswer(String remoteSessionId, {String sdp = 'v=0 answer'}) =>
      emitIncoming(
        AnswerReceived(
          answer: WebRtcAnswer(remoteSessionId: remoteSessionId, sdp: sdp),
        ),
      );

  void emitOffer(String remoteSessionId, {String sdp = 'v=0 offer'}) =>
      emitIncoming(
        OfferReceived(
          offer: WebRtcOffer(remoteSessionId: remoteSessionId, sdp: sdp),
        ),
      );

  void emitIceCandidate(
    String remoteSessionId,
    String candidate, {
    String? sdpMid = '0',
    int? sdpMLineIndex = 0,
  }) => emitIncoming(
    IceCandidateReceived(
      candidate: WebRtcIceCandidate(
        remoteSessionId: remoteSessionId,
        candidate: candidate,
        sdpMid: sdpMid,
        sdpMLineIndex: sdpMLineIndex,
      ),
    ),
  );
}
