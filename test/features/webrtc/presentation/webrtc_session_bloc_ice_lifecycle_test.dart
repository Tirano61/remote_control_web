import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/signaling/domain/entities/signaling_relay_result.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/signaling_error_code.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_ice_configuration.dart';
import 'package:remote_control_web/features/webrtc/presentation/bloc/webrtc_session/webrtc_session_bloc.dart';

import '../../../support/webrtc_test_doubles.dart';

Future<void> settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// WEB Prompt 28, audit finding: the drain of the local ICE queue was guarded
/// by a plain `bool`. A drain awaiting a relay the backend never acknowledged
/// kept it `true` after its negotiation was released, and the next negotiation
/// found the queue "already draining": the candidates it gathered meanwhile
/// were never relayed. The drain now belongs to one generation.
void main() {
  const sessionId = '3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10';
  const otherSessionId = '9a0f3d1b-4c88-9e64-6f2a-5c7e8b103d1b';

  late FakeWebRtcPeerClient peers;
  late FakeTechnicianSignalingClient signaling;
  late WebRtcSessionBloc bloc;
  late Completer<void> heldRelay;

  setUp(() {
    peers = FakeWebRtcPeerClient();
    signaling = FakeTechnicianSignalingClient()
      ..joinedRemoteSessionId = sessionId;
    bloc = WebRtcSessionBloc(
      peerClient: peers,
      signalingClient: signaling,
      iceConfiguration: const WebRtcIceConfiguration(),
    );
    heldRelay = Completer<void>();
  });

  tearDown(() async {
    if (!heldRelay.isCompleted) heldRelay.complete();
    await bloc.close();
    await signaling.dispose();
  });

  Future<void> negotiate([String id = sessionId]) async {
    bloc.add(WebRtcNegotiationRequested(id));
    await settle();
  }

  /// A negotiation whose first local candidate is being relayed, and the
  /// backend does not acknowledge it. Later relays are answered normally.
  Future<FakeWebRtcPeerSession> holdALocalCandidateRelay() async {
    await negotiate();
    final first = peers.last;
    signaling.iceCandidateGate = heldRelay.future;
    first.emitLocalCandidate('old-1');
    await settle();
    // Gathered while the first relay is still waiting.
    first.emitLocalCandidate('old-2');
    await settle();
    signaling.iceCandidateGate = null;
    expect(bloc.isDrainingLocalIce, isTrue);
    expect(signaling.relayLog, ['offer', 'ice:old-1']);
    return first;
  }

  /// The candidates of the negotiation that follows go out while the old
  /// relay is still unanswered, and the old one never sends anything more.
  Future<void> expectNextNegotiationRelaysItsCandidates(
    String id, {
    required int offersBefore,
  }) async {
    signaling.joinedRemoteSessionId = id;
    await negotiate(id);
    expect(signaling.sentOffers, hasLength(offersBefore + 1));
    peers.last
      ..emitLocalCandidate('new-1')
      ..emitLocalCandidate('new-2');
    await settle();

    expect(
      signaling.relayLog.where((entry) => entry.startsWith('ice:new')),
      ['ice:new-1', 'ice:new-2'],
    );
    expect(bloc.isDrainingLocalIce, isFalse);

    // The old relay is finally answered: its drain stops at the generation
    // check and leaves the current queue alone.
    heldRelay.complete();
    await settle();
    expect(signaling.relayLog.where((entry) => entry == 'ice:old-2'), isEmpty);
    expect(
      signaling.relayLog.where((entry) => entry.startsWith('ice:new')),
      ['ice:new-1', 'ice:new-2'],
    );
    expect(bloc.isDrainingLocalIce, isFalse);
  }

  group('a drain does not outlive its negotiation', () {
    test('the assistance ends (FINALIZAR, SYSTEM, sign out)', () async {
      final first = await holdALocalCandidateRelay();

      bloc.add(const WebRtcSessionTerminated());
      await settle();

      expect(first.isClosed, isTrue);
      expect(bloc.isDrainingLocalIce, isFalse);
      await expectNextNegotiationRelaysItsCandidates(sessionId, offersBefore: 1);
    });

    test('the peer connection fails', () async {
      final first = await holdALocalCandidateRelay();

      first.emitPeerState(WebRtcPeerConnectionState.failed);
      await settle();

      expect(bloc.state, isA<WebRtcFailed>());
      expect(bloc.isDrainingLocalIce, isFalse);
      await expectNextNegotiationRelaysItsCandidates(sessionId, offersBefore: 1);
    });

    test('the peer connection closes', () async {
      final first = await holdALocalCandidateRelay();

      first.emitPeerState(WebRtcPeerConnectionState.closed);
      await settle();

      expect(bloc.isDrainingLocalIce, isFalse);
      await expectNextNegotiationRelaysItsCandidates(sessionId, offersBefore: 1);
    });

    test('the signaling room is lost before the connection', () async {
      final first = await holdALocalCandidateRelay();

      bloc.add(const WebRtcSignalingLost());
      await settle();

      expect(first.isClosed, isTrue);
      expect(bloc.state, isA<WebRtcIdle>());
      expect(bloc.isDrainingLocalIce, isFalse);
      await expectNextNegotiationRelaysItsCandidates(sessionId, offersBefore: 1);
    });

    test('another negotiation replaces it', () async {
      final first = await holdALocalCandidateRelay();

      await expectNextNegotiationRelaysItsCandidates(
        otherSessionId,
        offersBefore: 1,
      );
      expect(first.isClosed, isTrue);
    });

    test('an offer of the next negotiation is not delivered', () async {
      final first = await holdALocalCandidateRelay();
      bloc.add(const WebRtcSessionTerminated());
      await settle();
      expect(first.isClosed, isTrue);

      signaling.offerResult = const SignalingRelayRefused(
        remoteSessionId: sessionId,
        error: SignalingErrorCode.unavailable,
      );
      await negotiate();
      expect(bloc.state, isA<WebRtcFailed>());
      expect(bloc.isDrainingLocalIce, isFalse);

      signaling.offerResult = null;
      await expectNextNegotiationRelaysItsCandidates(sessionId, offersBefore: 2);
    });

    test('closing the BLoC with a relay in flight', () async {
      await holdALocalCandidateRelay();

      await bloc.close();
      expect(bloc.isDrainingLocalIce, isFalse);

      heldRelay.complete();
      await settle();
      // Nothing of the released negotiation went out after the close.
      expect(signaling.relayLog, ['offer', 'ice:old-1']);
    });
  });

  group('remote candidates', () {
    test('a browser call still in flight does not hold the next negotiation '
        'back', () async {
      await negotiate();
      final first = peers.last;
      signaling.emitAnswer(sessionId);
      await settle();
      first.addIceCandidateGate = heldRelay.future;
      signaling
        ..emitIceCandidate(sessionId, 'old-1')
        ..emitIceCandidate(sessionId, 'old-2');
      await settle();
      expect(bloc.isDrainingRemoteIce, isTrue);

      bloc.add(const WebRtcSessionTerminated());
      await settle();
      expect(bloc.isDrainingRemoteIce, isFalse);

      await negotiate();
      final second = peers.last;
      signaling.emitAnswer(sessionId);
      await settle();
      signaling.emitIceCandidate(sessionId, 'new-1');
      await settle();

      expect(
        second.addedIceCandidates.map((candidate) => candidate.candidate),
        ['new-1'],
      );

      heldRelay.complete();
      await settle();
      // The old browser call ends, and nothing of it reaches the new peer.
      expect(
        second.addedIceCandidates.map((candidate) => candidate.candidate),
        ['new-1'],
      );
      expect(bloc.isDrainingRemoteIce, isFalse);
    });
  });
}
