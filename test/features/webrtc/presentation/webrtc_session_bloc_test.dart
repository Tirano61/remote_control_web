import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/remote_control/domain/entities/normalized_remote_point.dart';
import 'package:remote_control_web/features/remote_control/domain/entities/remote_control_ack.dart';
import 'package:remote_control_web/features/remote_control/domain/entities/remote_control_command.dart';
import 'package:remote_control_web/features/remote_control/domain/entities/remote_control_status.dart';
import 'package:remote_control_web/features/remote_control/domain/services/remote_control_command_id_generator.dart';
import 'package:remote_control_web/features/signaling/domain/entities/signaling_relay_result.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/signaling_error_code.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';
import 'package:remote_control_web/features/webrtc/domain/services/ice_configuration_source.dart';
import 'package:remote_control_web/features/webrtc/presentation/bloc/webrtc_session/webrtc_session_bloc.dart';

import '../../../support/ice_configuration_test_doubles.dart';
import '../../../support/webrtc_test_doubles.dart';

/// Lets the event loop drain, so the BLoC processes what was queued. Several
/// steps chain across futures, hence more than one turn.
Future<void> settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Hands out exactly the ids it was given.
class _FixedCommandIds implements RemoteControlCommandIdGenerator {
  _FixedCommandIds(List<String> ids) : _ids = ids.iterator;

  final Iterator<String> _ids;

  @override
  String next(RemoteCommandKind kind) {
    _ids.moveNext();
    return _ids.current;
  }

  @override
  String nextTouch() => throw UnimplementedError('no touch here');
}

void main() {
  const sessionId = '3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10';
  const otherSessionId = '9a0f3d1b-4c88-9e64-6f2a-5c7e8b103d1b';

  late FakeWebRtcPeerClient peers;
  late FakeTechnicianSignalingClient signaling;
  late WebRtcSessionBloc bloc;

  void build({IceConfigurationSource? iceConfigurations}) {
    bloc = WebRtcSessionBloc(
      peerClient: peers,
      signalingClient: signaling,
      iceConfigurations: iceConfigurations ?? FakeIceConfigurationSource(),
    );
  }

  setUp(() {
    peers = FakeWebRtcPeerClient();
    signaling = FakeTechnicianSignalingClient()
      ..joinedRemoteSessionId = sessionId;
    build();
  });

  tearDown(() async {
    await bloc.close();
    await signaling.dispose();
  });

  /// Everything the console checks before negotiating is true.
  Future<void> negotiate([String id = sessionId]) async {
    bloc.add(WebRtcNegotiationRequested(id));
    await settle();
  }

  /// A negotiation that reached `connected` with its channel open.
  Future<void> connect() async {
    await negotiate();
    peers.last
      ..emitControlChannelState(WebRtcDataChannelState.open)
      ..emitPeerState(WebRtcPeerConnectionState.connected);
    await settle();
  }

  group('the remote screen', () {
    test('it is asked for once per negotiation, before the offer', () async {
      await negotiate();
      // Repeated readiness reuses the negotiation, so nothing is prepared
      // twice and the offer keeps a single video section.
      await negotiate();

      expect(peers.sessions, hasLength(1));
      expect(peers.last.prepareScreenVideoReceiverCount, 1);
      expect(
        peers.last.calls.indexOf('video') < peers.last.calls.indexOf('offer'),
        isTrue,
      );
    });

    test('a new negotiation asks for it again', () async {
      await negotiate();
      await negotiate(otherSessionId);

      expect(peers.sessions, hasLength(2));
      expect(peers.sessions.first.prepareScreenVideoReceiverCount, 1);
      expect(peers.sessions.last.prepareScreenVideoReceiverCount, 1);
    });

    test('no track at all is a normal connected session', () async {
      await connect();

      // The tablet does not capture its screen yet. That takes nothing away
      // from the assistance: the peers are connected and control is open.
      expect(bloc.state, isA<WebRtcConnected>());
      expect(bloc.state.isConnected, isTrue);
      expect(bloc.state.isControlChannelOpen, isTrue);
    });

    test('a track arriving does not change the connection itself', () async {
      await connect();

      peers.last.emitRemoteVideoTrack();
      await settle();

      // "A screen is available" is a separate question from "the peers can
      // talk": the connection is exactly what it was.
      expect(bloc.state, isA<WebRtcConnected>());
      expect(bloc.state.isConnected, isTrue);
      expect(bloc.state.isControlChannelOpen, isTrue);
      expect(bloc.state.remoteSessionId, sessionId);
    });

    test('a track arriving mid-negotiation completes nothing', () async {
      await negotiate();

      peers.last.emitRemoteVideoTrack();
      await settle();

      expect(bloc.state, isA<WebRtcConnecting>());
      expect(bloc.state.isConnected, isFalse);
    });

    test('a track from a replaced peer connection is dropped', () async {
      await negotiate();
      final abandoned = peers.last;
      await negotiate(otherSessionId);

      abandoned.emitRemoteVideoTrack();
      await settle();

      expect(bloc.state.remoteSessionId, otherSessionId);
      expect(bloc.state, isA<WebRtcConnecting>());
      // The stale peer's frames never reach the screen.
      expect(bloc.state.remoteVideoTrack, isNull);
    });
  });

  group('the remote video track', () {
    test('no screen until a track arrives', () async {
      await connect();

      expect(bloc.state.remoteVideoTrack, isNull);
      expect(bloc.state.hasRemoteVideo, isFalse);
    });

    test('RemoteVideoTrackAvailable keeps the track in the state', () async {
      await connect();

      final track = peers.last.emitRemoteVideoTrack('screen-0');
      await settle();

      expect(bloc.state.remoteVideoTrack, same(track));
      expect(bloc.state.hasRemoteVideo, isTrue);
    });

    test('a track received while connecting is still there once connected', () async {
      await negotiate();
      // `ontrack` fires when the answer is applied, before ICE completes.
      final track = peers.last.emitRemoteVideoTrack();
      await settle();
      expect(bloc.state.remoteVideoTrack, same(track));

      peers.last
        ..emitControlChannelState(WebRtcDataChannelState.open)
        ..emitPeerState(WebRtcPeerConnectionState.connected);
      await settle();

      expect(bloc.state, isA<WebRtcConnected>());
      expect(bloc.state.remoteVideoTrack, same(track));
    });

    test('a control channel change keeps the track', () async {
      await connect();
      final track = peers.last.emitRemoteVideoTrack();
      await settle();

      peers.last.emitControlChannelState(WebRtcDataChannelState.closing);
      await settle();

      expect(bloc.state.controlChannelState, WebRtcDataChannelState.closing);
      expect(bloc.state.remoteVideoTrack, same(track));
    });

    test('a later track of the same peer connection replaces it', () async {
      await connect();
      peers.last.emitRemoteVideoTrack('screen-a');
      await settle();

      final second = peers.last.emitRemoteVideoTrack('screen-b');
      await settle();

      expect(bloc.state.remoteVideoTrack, same(second));
    });

    test('a new generation starts without a screen and takes its own', () async {
      await connect();
      final first = peers.last.emitRemoteVideoTrack('screen-a');
      await settle();

      await negotiate(otherSessionId);
      expect(bloc.state.remoteVideoTrack, isNull);

      // The replaced peer keeps firing for a while: ignored.
      peers.sessions.first.emitRemoteVideoTrack('late-a');
      await settle();
      expect(bloc.state.remoteVideoTrack, isNull);

      final second = peers.last.emitRemoteVideoTrack('screen-b');
      await settle();

      expect(bloc.state.remoteVideoTrack, same(second));
      expect(bloc.state.remoteVideoTrack, isNot(same(first)));
    });

    test('WebRTC terminating clears it', () async {
      await connect();
      peers.last.emitRemoteVideoTrack();
      await settle();

      bloc.add(const WebRtcSessionTerminated());
      await settle();

      expect(bloc.state, isA<WebRtcIdle>());
      expect(bloc.state.remoteVideoTrack, isNull);
    });

    test('a track after the assistance ended is ignored', () async {
      await connect();
      final closed = peers.last;
      bloc.add(const WebRtcSessionTerminated());
      await settle();

      closed.emitRemoteVideoTrack();
      await settle();

      expect(bloc.state, isA<WebRtcIdle>());
      expect(bloc.state.remoteVideoTrack, isNull);
    });

    test('a failed peer connection takes the screen with it', () async {
      await connect();
      peers.last.emitRemoteVideoTrack();
      await settle();

      peers.last.emitPeerState(WebRtcPeerConnectionState.failed);
      await settle();

      expect(bloc.state, isA<WebRtcFailed>());
      expect(bloc.state.remoteVideoTrack, isNull);
    });

    test('a closed peer connection takes the screen with it', () async {
      await connect();
      peers.last.emitRemoteVideoTrack();
      await settle();

      peers.last.emitPeerState(WebRtcPeerConnectionState.closed);
      await settle();

      expect(bloc.state, isA<WebRtcClosed>());
      expect(bloc.state.remoteVideoTrack, isNull);
    });

    test('a transient disconnection keeps it, as it keeps the peer', () async {
      await connect();
      final track = peers.last.emitRemoteVideoTrack();
      await settle();

      peers.last.emitPeerState(WebRtcPeerConnectionState.disconnected);
      await settle();

      // The existing policy: `disconnected` destroys nothing.
      expect(bloc.state, isA<WebRtcInterrupted>());
      expect(bloc.state.remoteVideoTrack, same(track));
    });

    test('losing signaling keeps a connected screen', () async {
      await connect();
      final track = peers.last.emitRemoteVideoTrack();
      await settle();

      bloc.add(const WebRtcSignalingLost());
      await settle();

      expect(bloc.state, isA<WebRtcConnected>());
      expect(bloc.state.remoteVideoTrack, same(track));
    });
  });

  group('starting a negotiation', () {
    test('nothing is created until the console asks for it', () async {
      expect(bloc.state, isA<WebRtcIdle>());
      expect(peers.sessions, isEmpty);
      expect(signaling.sentOffers, isEmpty);
    });

    test('the offerer creates the peer, the channel and the offer', () async {
      await negotiate();

      expect(peers.sessions, hasLength(1));
      // Everything the offer must describe exists before it is created: the
      // control channel is what puts the SCTP m-section into the SDP, and the
      // receive-only video section is what lets the tablet attach its screen.
      expect(peers.last.calls, ['channel', 'video', 'offer']);
      expect(peers.last.prepareScreenVideoReceiverCount, 1);
      expect(signaling.sentOffers.single.remoteSessionId, sessionId);
      expect(signaling.sentOffers.single.sdp, peers.last.offerSdp);
      expect(bloc.state, isA<WebRtcConnecting>());
    });

    test('the ICE configuration is the one issued for the session', () async {
      await bloc.close();
      final source = FakeIceConfigurationSource()
        ..outcome = IceConfigurationReady(turnConfiguration(1));
      build(iceConfigurations: source);

      await negotiate();

      expect(source.asked, [sessionId]);
      expect(peers.configurations.single, turnConfiguration(1));
    });

    test('an empty ICE configuration is valid and is the default', () async {
      await negotiate();

      expect(peers.configurations.single.isLanOnly, isTrue);
    });

    test('repeated readiness never creates a second peer connection', () async {
      await negotiate();
      // Another `peer-joined`, a refreshed RemoteSession, a rejoin.
      await negotiate();
      await negotiate();

      expect(peers.sessions, hasLength(1));
      expect(signaling.sentOffers, hasLength(1));
    });

    test('a request while the peer connection is being created is dropped', () async {
      final gate = Completer<void>();
      peers.createGate = gate.future;
      bloc.add(const WebRtcNegotiationRequested(sessionId));
      await settle();
      expect(bloc.state, isA<WebRtcPreparing>());

      bloc.add(const WebRtcNegotiationRequested(sessionId));
      gate.complete();
      await settle();

      expect(peers.sessions, hasLength(1));
      expect(signaling.sentOffers, hasLength(1));
    });

    test('a different session replaces the negotiation', () async {
      await negotiate();
      final first = peers.last;

      await negotiate(otherSessionId);

      expect(first.isClosed, isTrue);
      expect(peers.sessions, hasLength(2));
      expect(bloc.state.remoteSessionId, otherSessionId);
    });

    test('a peer connection that could not be created is a failure', () async {
      peers.createError = StateError('no browser');

      await negotiate();

      expect(bloc.state, isA<WebRtcFailed>());
      expect(
        (bloc.state as WebRtcFailed).reason,
        WebRtcFailureReason.negotiationFailed,
      );
      expect(signaling.sentOffers, isEmpty);
    });
  });

  group('relaying the offer', () {
    test('a refused relay ends the negotiation and releases the peer', () async {
      signaling.offerResult = const SignalingRelayRefused(
        remoteSessionId: sessionId,
        error: SignalingErrorCode.notJoined,
      );

      await negotiate();

      expect(bloc.state, isA<WebRtcFailed>());
      expect(
        (bloc.state as WebRtcFailed).reason,
        WebRtcFailureReason.offerNotDelivered,
      );
      expect(peers.last.isClosed, isTrue);
      // Never resent: no retry loop of the same offer.
      expect(signaling.sentOffers, hasLength(1));
    });

    test('an offer that never reached the wire is not a negotiation', () async {
      signaling.offerResult = const SignalingRelayNotSent(
        SignalingNotSentReason.notConnected,
      );

      await negotiate();

      expect(bloc.state, isA<WebRtcFailed>());
      expect(peers.last.isClosed, isTrue);
    });

    test('an unanswered relay is not a negotiation either', () async {
      signaling.offerResult = const SignalingRelayUnanswered(
        SignalingRelayUnansweredReason.timeout,
      );

      await negotiate();

      expect(bloc.state, isA<WebRtcFailed>());
    });

    test('a delivered offer does not mean a connection', () async {
      await negotiate();

      expect(bloc.state, isA<WebRtcConnecting>());
      expect(bloc.state.isConnected, isFalse);
    });
  });

  group('local ICE candidates', () {
    test('none is relayed before the offer was acknowledged', () async {
      final gate = Completer<void>();
      signaling.offerGate = gate.future;
      await negotiate();
      expect(bloc.state, isA<WebRtcOffering>());

      // setLocalDescription already started the gathering.
      peers.last
        ..emitLocalCandidate('A')
        ..emitLocalCandidate('B');
      await settle();

      expect(signaling.sentIceCandidates, isEmpty);

      gate.complete();
      await settle();

      // Flushed in the order WebRTC produced them, after the offer.
      expect(signaling.relayLog, ['offer', 'ice:A', 'ice:B']);
    });

    test('candidates gathered afterwards go out as they come', () async {
      await negotiate();

      peers.last.emitLocalCandidate('C');
      await settle();
      peers.last.emitLocalCandidate('D');
      await settle();

      expect(
        signaling.sentIceCandidates.map((candidate) => candidate.candidate),
        ['C', 'D'],
      );
    });

    test('candidates are relayed with their sdpMid and sdpMLineIndex', () async {
      await negotiate();

      peers.last.emitLocalCandidate('candidate:1 1 udp 1 192.0.2.10 1 typ host');
      await settle();

      final relayed = signaling.sentIceCandidates.single;
      expect(relayed.remoteSessionId, sessionId);
      expect(relayed.sdpMid, '0');
      expect(relayed.sdpMLineIndex, 0);
    });

    test('a refused candidate never closes a connected session', () async {
      await connect();
      signaling.iceCandidateResult = const SignalingRelayRefused(
        remoteSessionId: sessionId,
        error: SignalingErrorCode.unavailable,
      );

      peers.last.emitLocalCandidate('E');
      await settle();

      expect(bloc.state, isA<WebRtcConnected>());
      expect(peers.last.isClosed, isFalse);
    });
  });

  group('incoming answer', () {
    test('it is applied once', () async {
      await negotiate();

      signaling.emitAnswer(sessionId);
      await settle();

      expect(peers.last.appliedAnswers, hasLength(1));
      expect(peers.last.appliedAnswers.single.remoteSessionId, sessionId);
    });

    test('a duplicate answer is ignored', () async {
      await negotiate();

      signaling.emitAnswer(sessionId);
      await settle();
      signaling.emitAnswer(sessionId);
      await settle();

      expect(peers.last.appliedAnswers, hasLength(1));
      expect(bloc.state, isA<WebRtcConnecting>());
    });

    test('an answer for another session is ignored', () async {
      await negotiate();

      signaling.emitAnswer(otherSessionId);
      await settle();

      expect(peers.last.appliedAnswers, isEmpty);
    });

    test('an answer without a negotiation creates nothing', () async {
      signaling.emitAnswer(sessionId);
      await settle();

      expect(peers.sessions, isEmpty);
      expect(bloc.state, isA<WebRtcIdle>());
    });

    test('an answer the browser rejected fails the negotiation', () async {
      await negotiate();
      peers.last.applyAnswerError = StateError('bad sdp');

      signaling.emitAnswer(sessionId);
      await settle();

      expect(bloc.state, isA<WebRtcFailed>());
      expect(peers.last.isClosed, isTrue);
    });
  });

  group('incoming offer', () {
    test('the console is the offerer and never answers one', () async {
      await negotiate();

      signaling.emitOffer(sessionId);
      await settle();

      expect(signaling.sentAnswers, isEmpty);
      // And it does not tear the current negotiation down either.
      expect(bloc.state, isA<WebRtcConnecting>());
      expect(peers.last.isClosed, isFalse);
    });

    test('an offer without a negotiation creates no peer connection', () async {
      signaling.emitOffer(sessionId);
      await settle();

      expect(peers.sessions, isEmpty);
      expect(signaling.sentAnswers, isEmpty);
    });
  });

  group('remote ICE candidates', () {
    test('none is applied before the answer', () async {
      await negotiate();

      signaling
        ..emitIceCandidate(sessionId, 'A')
        ..emitIceCandidate(sessionId, 'B');
      await settle();

      expect(peers.last.addedIceCandidates, isEmpty);

      signaling.emitAnswer(sessionId);
      await settle();

      // The remote description first, then the queue, in order.
      expect(peers.last.calls, [
        'channel',
        'video',
        'offer',
        'answer',
        'candidate',
        'candidate',
      ]);
      expect(
        peers.last.addedIceCandidates.map((candidate) => candidate.candidate),
        ['A', 'B'],
      );
    });

    test('candidates arriving after the answer are applied directly', () async {
      await negotiate();
      signaling.emitAnswer(sessionId);
      await settle();

      signaling.emitIceCandidate(sessionId, 'C');
      await settle();

      expect(
        peers.last.addedIceCandidates.map((candidate) => candidate.candidate),
        ['C'],
      );
    });

    test('an end-of-candidates marker is not discarded', () async {
      await negotiate();
      signaling.emitAnswer(sessionId);
      await settle();

      // The contract allows the empty candidate string.
      signaling.emitIceCandidate(sessionId, '');
      await settle();

      expect(peers.last.addedIceCandidates.single.isEndOfCandidates, isTrue);
    });

    test('a candidate for another session is ignored', () async {
      await negotiate();
      signaling.emitAnswer(sessionId);
      await settle();

      signaling.emitIceCandidate(otherSessionId, 'X');
      await settle();

      expect(peers.last.addedIceCandidates, isEmpty);
    });

    test('a candidate the browser refused does not break anything', () async {
      await connect();
      signaling.emitAnswer(sessionId);
      await settle();
      peers.last.addIceCandidateError = StateError('bad candidate');

      signaling.emitIceCandidate(sessionId, 'Y');
      await settle();

      expect(bloc.state, isA<WebRtcConnected>());
      expect(peers.last.isClosed, isFalse);
    });
  });

  group('peer connection states', () {
    test('connecting is reported while the offer is still out', () async {
      final gate = Completer<void>();
      signaling.offerGate = gate.future;
      await negotiate();

      peers.last.emitPeerState(WebRtcPeerConnectionState.connecting);
      await settle();

      expect(bloc.state, isA<WebRtcConnecting>());
      gate.complete();
      await settle();
    });

    test('connected is the moment the peers can talk', () async {
      await negotiate();

      peers.last.emitPeerState(WebRtcPeerConnectionState.connected);
      await settle();

      expect(bloc.state, isA<WebRtcConnected>());
      expect(bloc.state.isConnected, isTrue);
      // The RemoteSession is not touched: no CONNECTING -> ACTIVE is invented.
      expect(bloc.state.remoteSessionId, sessionId);
    });

    test('disconnected is transient and destroys nothing', () async {
      await connect();

      peers.last.emitPeerState(WebRtcPeerConnectionState.disconnected);
      await settle();

      expect(bloc.state, isA<WebRtcInterrupted>());
      expect(peers.last.isClosed, isFalse);

      // And it may come back on its own.
      peers.last.emitPeerState(WebRtcPeerConnectionState.connected);
      await settle();
      expect(bloc.state, isA<WebRtcConnected>());
    });

    test('failed releases the negotiation without retrying', () async {
      await negotiate();

      peers.last.emitPeerState(WebRtcPeerConnectionState.failed);
      await settle();

      expect(bloc.state, isA<WebRtcFailed>());
      expect(
        (bloc.state as WebRtcFailed).reason,
        WebRtcFailureReason.connectionFailed,
      );
      expect(peers.last.isClosed, isTrue);
      expect(signaling.sentOffers, hasLength(1));
    });

    test('closed is reported and releases the resources', () async {
      await negotiate();

      peers.last.emitPeerState(WebRtcPeerConnectionState.closed);
      await settle();

      expect(bloc.state, isA<WebRtcClosed>());
      expect(peers.last.isClosed, isTrue);
    });

    test('new changes nothing on its own', () async {
      await negotiate();

      peers.last.emitPeerState(WebRtcPeerConnectionState.fresh);
      await settle();

      expect(bloc.state, isA<WebRtcConnecting>());
    });
  });

  group('control channel', () {
    test('its state is tracked apart from the peer connection', () async {
      await negotiate();

      peers.last.emitControlChannelState(WebRtcDataChannelState.connecting);
      await settle();
      expect(bloc.state.controlChannelState, WebRtcDataChannelState.connecting);
      expect(bloc.state.isControlChannelOpen, isFalse);

      peers.last.emitControlChannelState(WebRtcDataChannelState.open);
      await settle();
      expect(bloc.state.isControlChannelOpen, isTrue);
      // Open channel, peer connection not connected yet: two different facts.
      expect(bloc.state.isConnected, isFalse);

      peers.last.emitControlChannelState(WebRtcDataChannelState.closing);
      await settle();
      expect(bloc.state.controlChannelState, WebRtcDataChannelState.closing);

      peers.last.emitControlChannelState(WebRtcDataChannelState.closed);
      await settle();
      expect(bloc.state.isControlChannelOpen, isFalse);
    });

    test('a connected peer keeps its channel state', () async {
      await connect();

      expect(bloc.state, isA<WebRtcConnected>());
      expect(bloc.state.isControlChannelOpen, isTrue);
    });

    test('an acknowledgement nobody asked for changes nothing', () async {
      await connect();
      final before = bloc.state;

      peers.last.emitRemoteControlAck('anything');
      await settle();

      expect(bloc.state, before);
    });
  });

  group('remote tap', () {
    const point = NormalizedRemotePoint(0.5, 0.25);

    RemoteControlStatus status() => bloc.state.remoteControl;
    RemoteCommandOutcome? outcome() => status().lastCommand?.outcome;

    void tap({String id = sessionId}) => bloc.add(
      WebRtcRemoteTapRequested(remoteSessionId: id, point: point),
    );

    /// Everything a tap needs: connected, `control` open, a track, ACTIVE.
    Future<void> ready() async {
      await connect();
      peers.last.emitRemoteVideoTrack();
      bloc.add(const WebRtcRemoteSessionActivityChanged(sessionId));
      await settle();
    }

    group('what it takes to send', () {
      test('everything together: the command goes out', () async {
        await ready();

        expect(bloc.state.canSendRemoteControl, isTrue);
        tap();
        await settle();

        expect(peers.last.sentRemoteControlCommands, [
          const RemoteTapCommand(id: 'tap-1', point: point),
        ]);
      });

      test('a session that is not ACTIVE', () async {
        await connect();
        peers.last.emitRemoteVideoTrack();
        await settle();

        tap();
        await settle();

        expect(bloc.state.canSendRemoteControl, isFalse);
        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });

      test('another session being ACTIVE', () async {
        await connect();
        peers.last.emitRemoteVideoTrack();
        bloc.add(const WebRtcRemoteSessionActivityChanged(otherSessionId));
        await settle();

        tap();
        await settle();

        expect(bloc.state.canSendRemoteControl, isFalse);
        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });

      test('a peer connection not connected', () async {
        await negotiate();
        peers.last
          ..emitControlChannelState(WebRtcDataChannelState.open)
          ..emitRemoteVideoTrack();
        bloc.add(const WebRtcRemoteSessionActivityChanged(sessionId));
        await settle();

        tap();
        await settle();

        expect(bloc.state.canSendRemoteControl, isFalse);
        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });

      test('a channel not open', () async {
        await negotiate();
        peers.last
          ..emitControlChannelState(WebRtcDataChannelState.connecting)
          ..emitPeerState(WebRtcPeerConnectionState.connected)
          ..emitRemoteVideoTrack();
        bloc.add(const WebRtcRemoteSessionActivityChanged(sessionId));
        await settle();

        tap();
        await settle();

        expect(bloc.state.canSendRemoteControl, isFalse);
        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });

      test('no video track', () async {
        await connect();
        bloc.add(const WebRtcRemoteSessionActivityChanged(sessionId));
        await settle();

        tap();
        await settle();

        expect(bloc.state.canSendRemoteControl, isFalse);
        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });

      test('a connection interrupted', () async {
        await ready();
        peers.last.emitPeerState(WebRtcPeerConnectionState.disconnected);
        await settle();

        tap();
        await settle();

        expect(bloc.state, isA<WebRtcInterrupted>());
        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });

      test('a click aimed at another session', () async {
        await ready();

        tap(id: otherSessionId);
        await settle();

        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });

      test('no negotiation at all', () async {
        tap();
        await settle();

        expect(peers.sessions, isEmpty);
        expect(bloc.state, isA<WebRtcIdle>());
      });

      test('a click while connecting is dropped, not kept for later', () async {
        await negotiate();
        tap();
        await settle();

        peers.last
          ..emitControlChannelState(WebRtcDataChannelState.open)
          ..emitPeerState(WebRtcPeerConnectionState.connected)
          ..emitRemoteVideoTrack();
        bloc.add(const WebRtcRemoteSessionActivityChanged(sessionId));
        await settle();

        expect(bloc.state.canSendRemoteControl, isTrue);
        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });
    });

    group('command lifecycle', () {
      test('tap -> sent -> pending -> ack ok -> confirmed', () async {
        await ready();

        tap();
        await settle();

        expect(peers.last.sentRemoteControlCommands, hasLength(1));
        expect(status().pendingCommands, 1);
        expect(outcome(), RemoteCommandOutcome.pending);

        peers.last.emitRemoteControlAck('tap-1');
        await settle();

        expect(status().pendingCommands, 0);
        expect(outcome(), RemoteCommandOutcome.confirmed);
      });

      const refusals = {
        RemoteControlError.accessibilityUnavailable:
            RemoteCommandOutcome.accessibilityUnavailable,
        RemoteControlError.sessionNotActive: RemoteCommandOutcome.sessionNotActive,
        RemoteControlError.gestureRejected: RemoteCommandOutcome.gestureRejected,
        RemoteControlError.invalidCommand: RemoteCommandOutcome.incompatible,
        RemoteControlError.unsupportedCommand: RemoteCommandOutcome.incompatible,
        RemoteControlError.unknown: RemoteCommandOutcome.incompatible,
      };

      refusals.forEach((error, expected) {
        test('tap -> ${error.code} -> $expected', () async {
          await ready();
          final session = peers.last;

          tap();
          await settle();
          session.emitRemoteControlAck('tap-1', error: error);
          await settle();

          expect(status().pendingCommands, 0);
          expect(outcome(), expected);
          // A refused gesture costs nothing but the gesture.
          expect(bloc.state, isA<WebRtcConnected>());
          expect(session.isClosed, isFalse);
          expect(bloc.state.canSendRemoteControl, isTrue);
          expect(session.sentRemoteControlCommands, hasLength(1));
        });
      });

      test('each tap has its own id', () async {
        await ready();

        tap();
        tap();
        await settle();

        final ids = peers.last.sentRemoteControlCommands.map((c) => c.id);
        expect(ids, ['tap-1', 'tap-2']);
      });

      test('the id comes from the injected generator', () async {
        await bloc.close();
        bloc = WebRtcSessionBloc(
          peerClient: peers,
          signalingClient: signaling,
          iceConfigurations: FakeIceConfigurationSource(),
          commandIdGenerator: _FixedCommandIds(['custom-id']),
        );
        await ready();

        tap();
        await settle();

        expect(peers.last.sentRemoteControlCommands.single.id, 'custom-id');
      });

      test('an ack resolves only the command it names', () async {
        await ready();
        tap();
        tap();
        await settle();
        expect(status().pendingCommands, 2);

        peers.last.emitRemoteControlAck('tap-2');
        await settle();

        expect(status().pendingCommands, 1);
        expect(outcome(), RemoteCommandOutcome.confirmed);
        expect(status().lastCommand!.commandId, 'tap-2');
      });

      test('the answer to an older tap says nothing about the last', () async {
        await ready();
        tap();
        tap();
        await settle();

        peers.last.emitRemoteControlAck(
          'tap-1',
          error: RemoteControlError.gestureRejected,
        );
        await settle();

        expect(status().pendingCommands, 1);
        expect(status().lastCommand!.commandId, 'tap-2');
        expect(outcome(), RemoteCommandOutcome.pending);
      });

      test('an unknown ack is ignored', () async {
        await ready();
        tap();
        await settle();

        peers.last.emitRemoteControlAck('tap-99');
        await settle();

        expect(status().pendingCommands, 1);
        expect(outcome(), RemoteCommandOutcome.pending);
      });

      test('a duplicate ack is ignored after the first', () async {
        await ready();
        tap();
        await settle();

        peers.last
          ..emitRemoteControlAck('tap-1')
          ..emitRemoteControlAck(
            'tap-1',
            error: RemoteControlError.gestureRejected,
          );
        await settle();

        expect(outcome(), RemoteCommandOutcome.confirmed);
        expect(status().pendingCommands, 0);
      });

      test('a channel that refuses the message is reported at once', () async {
        await ready();
        peers.last.acceptsRemoteControlCommands = false;

        tap();
        await settle();

        expect(status().pendingCommands, 0);
        expect(outcome(), RemoteCommandOutcome.notSent);
      });
    });

    group('timeout', () {
      const margin = Duration(milliseconds: 30);

      Future<void> withShortTimeout() async {
        await bloc.close();
        bloc = WebRtcSessionBloc(
          peerClient: peers,
          signalingClient: signaling,
          iceConfigurations: FakeIceConfigurationSource(),
          remoteCommandMargin: margin,
        );
        await ready();
      }

      /// Longer than the deadline of a lone tap: its 50 ms and the margin.
      Future<void> outlive() async {
        await Future<void>.delayed(
          (RemoteTapCommand.gestureDuration + margin) * 2,
        );
        await settle();
      }

      test('a margin of three seconds, unless told otherwise', () {
        expect(
          WebRtcSessionBloc.defaultRemoteCommandMargin,
          const Duration(seconds: 3),
        );
      });

      test('no answer in time is reported as such', () async {
        await withShortTimeout();

        tap();
        await settle();
        await outlive();

        expect(status().pendingCommands, 0);
        expect(outcome(), RemoteCommandOutcome.timedOut);
      });

      test('the tap is not sent again', () async {
        await withShortTimeout();

        tap();
        await settle();
        await outlive();
        await outlive();

        // The gesture may have run with its acknowledgement lost.
        expect(peers.last.sentRemoteControlCommands, hasLength(1));
      });

      test('an answer in time cancels the deadline', () async {
        await withShortTimeout();

        tap();
        await settle();
        peers.last.emitRemoteControlAck('tap-1');
        await settle();
        await outlive();

        expect(outcome(), RemoteCommandOutcome.confirmed);
      });

      test('an answer after the deadline changes nothing', () async {
        await withShortTimeout();

        tap();
        await settle();
        await outlive();
        peers.last.emitRemoteControlAck('tap-1');
        await settle();

        expect(outcome(), RemoteCommandOutcome.timedOut);
      });

      test('the deadline of a closed negotiation reports nothing', () async {
        await withShortTimeout();
        tap();
        await settle();

        bloc.add(const WebRtcSessionTerminated());
        await settle();
        await outlive();

        expect(bloc.state, isA<WebRtcIdle>());
      });
    });

    group('channel closed', () {
      for (final channelState in const [
        WebRtcDataChannelState.closing,
        WebRtcDataChannelState.closed,
      ]) {
        test('${channelState.name}: pending is cleared at once', () async {
          await ready();
          tap();
          await settle();

          peers.last.emitControlChannelState(channelState);
          await settle();

          // Without waiting for any deadline, and never as a success.
          expect(status().pendingCommands, 0);
          expect(outcome(), RemoteCommandOutcome.channelClosed);
          expect(bloc.state.canSendRemoteControl, isFalse);
        });
      }

      test('an answer already given is not rewritten', () async {
        await ready();
        tap();
        await settle();
        peers.last.emitRemoteControlAck('tap-1');
        await settle();

        peers.last.emitControlChannelState(WebRtcDataChannelState.closed);
        await settle();

        expect(outcome(), RemoteCommandOutcome.confirmed);
      });

      test('nothing can be sent until it reopens', () async {
        await ready();
        peers.last.emitControlChannelState(WebRtcDataChannelState.closed);
        await settle();

        tap();
        await settle();

        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });
    });

    group('the session stops being ACTIVE', () {
      test('pending and feedback are cleared, and clicks stop', () async {
        await ready();
        tap();
        await settle();
        final session = peers.last;

        bloc.add(const WebRtcRemoteSessionActivityChanged(null));
        await settle();

        expect(status(), const RemoteControlStatus());
        expect(bloc.state.canSendRemoteControl, isFalse);
        // WebRTC is not what ended: only remote control stopped.
        expect(bloc.state, isA<WebRtcConnected>());
        expect(session.isClosed, isFalse);

        tap();
        await settle();

        expect(session.sentRemoteControlCommands, hasLength(1));
      });

      test('an answer arriving afterwards resolves nothing', () async {
        await ready();
        tap();
        await settle();
        bloc.add(const WebRtcRemoteSessionActivityChanged(null));
        await settle();

        peers.last.emitRemoteControlAck('tap-1');
        await settle();

        expect(status().lastCommand, isNull);
      });

      test('another session becoming ACTIVE clears it too', () async {
        await ready();
        tap();
        await settle();

        bloc.add(const WebRtcRemoteSessionActivityChanged(otherSessionId));
        await settle();

        expect(status().pendingCommands, 0);
        expect(status().lastCommand, isNull);
        expect(bloc.state.canSendRemoteControl, isFalse);
      });

      test('being told the same thing again changes nothing', () async {
        await ready();
        tap();
        await settle();

        bloc.add(const WebRtcRemoteSessionActivityChanged(sessionId));
        await settle();

        expect(status().pendingCommands, 1);
        expect(outcome(), RemoteCommandOutcome.pending);
      });

      test('the assistance ending clears it all', () async {
        await ready();
        tap();
        await settle();

        bloc.add(const WebRtcSessionTerminated());
        await settle();

        expect(bloc.state, isA<WebRtcIdle>());
        expect(bloc.state.remoteControl, const RemoteControlStatus());
      });

      test('nothing survives into the next assistance', () async {
        await ready();
        tap();
        await settle();
        bloc.add(const WebRtcSessionTerminated());
        await settle();

        await negotiate(otherSessionId);
        peers.last
          ..emitControlChannelState(WebRtcDataChannelState.open)
          ..emitPeerState(WebRtcPeerConnectionState.connected)
          ..emitRemoteVideoTrack();
        await settle();

        // REST has not said this one is ACTIVE yet.
        expect(bloc.state.canSendRemoteControl, isFalse);
        expect(status(), const RemoteControlStatus());
      });

      test('being ACTIVE is known before the negotiation exists', () async {
        // An F5: REST answers before there is any peer connection.
        bloc.add(const WebRtcRemoteSessionActivityChanged(sessionId));
        await settle();

        await connect();
        peers.last.emitRemoteVideoTrack();
        await settle();

        expect(status().isSessionActive, isTrue);
        expect(bloc.state.canSendRemoteControl, isTrue);
      });
    });

    group('generations', () {
      /// A generator that repeats ids, so that an old acknowledgement could
      /// resolve a new command if anything but the generation stopped it.
      Future<void> withRepeatedIds() async {
        await bloc.close();
        bloc = WebRtcSessionBloc(
          peerClient: peers,
          signalingClient: signaling,
          iceConfigurations: FakeIceConfigurationSource(),
          commandIdGenerator: _FixedCommandIds(['tap-1', 'tap-1']),
        );
      }

      test('a new peer connection starts with nothing pending', () async {
        await ready();
        tap();
        await settle();
        expect(status().pendingCommands, 1);

        await negotiate(otherSessionId);

        expect(status().pendingCommands, 0);
        expect(status().lastCommand, isNull);
      });

      test('an ack of the replaced channel resolves nothing new', () async {
        await withRepeatedIds();
        await ready();
        final replaced = peers.last;
        tap();
        await settle();

        // The same session gets a new peer connection.
        peers.last.emitPeerState(WebRtcPeerConnectionState.failed);
        await settle();
        await negotiate();
        final current = peers.last;
        expect(current, isNot(same(replaced)));
        current
          ..emitControlChannelState(WebRtcDataChannelState.open)
          ..emitPeerState(WebRtcPeerConnectionState.connected)
          ..emitRemoteVideoTrack();
        await settle();
        tap();
        await settle();
        expect(current.sentRemoteControlCommands.single.id, 'tap-1');

        replaced.emitRemoteControlAck('tap-1');
        await settle();

        expect(status().pendingCommands, 1);
        expect(outcome(), RemoteCommandOutcome.pending);

        current.emitRemoteControlAck('tap-1');
        await settle();

        expect(status().pendingCommands, 0);
        expect(outcome(), RemoteCommandOutcome.confirmed);
      });

      test('a peer connection that failed takes its pending with it', () async {
        await ready();
        tap();
        await settle();

        peers.last.emitPeerState(WebRtcPeerConnectionState.failed);
        await settle();

        expect(bloc.state, isA<WebRtcFailed>());
        expect(bloc.state.remoteControl, const RemoteControlStatus());
      });
    });

    test('closing the BLoC cancels every deadline', () async {
      await ready();
      tap();
      await settle();

      await bloc.close();
      // Nothing left to fire: a timer would have added to a closed BLoC.
      await Future<void>.delayed(Duration.zero);
    });
  });

  group('remote swipe', () {
    const start = NormalizedRemotePoint(0.5, 0.8);
    const end = NormalizedRemotePoint(0.5, 0.2);
    const tapPoint = NormalizedRemotePoint(0.5, 0.25);

    RemoteControlStatus status() => bloc.state.remoteControl;
    RemoteCommandOutcome? outcome() => status().lastCommand?.outcome;

    void swipe({String id = sessionId, int durationMs = 350}) => bloc.add(
      WebRtcRemoteSwipeRequested(
        remoteSessionId: id,
        start: start,
        end: end,
        durationMs: durationMs,
      ),
    );

    void tap() => bloc.add(
      const WebRtcRemoteTapRequested(
        remoteSessionId: sessionId,
        point: tapPoint,
      ),
    );

    Future<void> ready() async {
      await connect();
      peers.last.emitRemoteVideoTrack();
      bloc.add(const WebRtcRemoteSessionActivityChanged(sessionId));
      await settle();
    }

    test('everything together: the command goes out once', () async {
      await ready();

      swipe();
      await settle();

      expect(peers.last.sentRemoteControlCommands, [
        RemoteSwipeCommand(
          id: 'swipe-1',
          start: start,
          end: end,
          durationMs: 350,
        ),
      ]);
      expect(status().pendingCommands, 1);
      expect(
        status().lastCommand,
        const RemoteCommandFeedback(
          commandId: 'swipe-1',
          kind: RemoteCommandKind.swipe,
          outcome: RemoteCommandOutcome.pending,
        ),
      );
    });

    group('the same gate as a tap', () {
      test('a session that is not ACTIVE', () async {
        await connect();
        peers.last.emitRemoteVideoTrack();
        await settle();

        swipe();
        await settle();

        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });

      test('a channel not open', () async {
        await ready();
        peers.last.emitControlChannelState(WebRtcDataChannelState.closed);
        await settle();

        swipe();
        await settle();

        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });

      test('no video track', () async {
        await connect();
        bloc.add(const WebRtcRemoteSessionActivityChanged(sessionId));
        await settle();

        swipe();
        await settle();

        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });

      test('a connection interrupted', () async {
        await ready();
        peers.last.emitPeerState(WebRtcPeerConnectionState.disconnected);
        await settle();

        swipe();
        await settle();

        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });

      test('a drag aimed at another session', () async {
        await ready();

        swipe(id: otherSessionId);
        await settle();

        expect(peers.last.sentRemoteControlCommands, isEmpty);
      });

      test('no negotiation at all', () async {
        swipe();
        await settle();

        expect(peers.sessions, isEmpty);
        expect(bloc.state, isA<WebRtcIdle>());
      });
    });

    group('its answer', () {
      test('ack ok: confirmed, and nothing pending', () async {
        await ready();
        swipe();
        await settle();

        peers.last.emitRemoteControlAck('swipe-1');
        await settle();

        expect(status().pendingCommands, 0);
        expect(outcome(), RemoteCommandOutcome.confirmed);
        expect(status().lastCommand!.kind, RemoteCommandKind.swipe);
      });

      const refusals = {
        RemoteControlError.accessibilityUnavailable:
            RemoteCommandOutcome.accessibilityUnavailable,
        RemoteControlError.sessionNotActive:
            RemoteCommandOutcome.sessionNotActive,
        RemoteControlError.gestureRejected:
            RemoteCommandOutcome.gestureRejected,
        RemoteControlError.invalidCommand: RemoteCommandOutcome.incompatible,
      };

      refusals.forEach((error, expected) {
        test('${error.code}: reported, never sent again or as a tap', () async {
          await ready();
          final session = peers.last;
          swipe();
          await settle();

          session.emitRemoteControlAck('swipe-1', error: error);
          await settle();

          expect(outcome(), expected);
          expect(status().pendingCommands, 0);
          expect(session.sentRemoteControlCommands, hasLength(1));
          expect(session.isClosed, isFalse);
          expect(bloc.state.canSendRemoteControl, isTrue);
        });
      });

      test('tap and swipe share one sequence of ids', () async {
        await ready();

        tap();
        swipe();
        tap();
        await settle();

        final ids = peers.last.sentRemoteControlCommands.map((c) => c.id);
        expect(ids, ['tap-1', 'swipe-2', 'tap-3']);
      });

      test('an ack resolves only the command it names', () async {
        await ready();
        tap();
        swipe();
        await settle();
        expect(status().pendingCommands, 2);

        peers.last.emitRemoteControlAck('tap-1');
        await settle();

        expect(status().pendingCommands, 1);
        expect(status().lastCommand!.commandId, 'swipe-2');
        expect(outcome(), RemoteCommandOutcome.pending);

        peers.last.emitRemoteControlAck('swipe-2');
        await settle();

        expect(status().pendingCommands, 0);
        expect(outcome(), RemoteCommandOutcome.confirmed);
      });

      test('unknown and duplicate acks are ignored', () async {
        await ready();
        swipe();
        await settle();

        peers.last.emitRemoteControlAck('swipe-99');
        await settle();
        expect(outcome(), RemoteCommandOutcome.pending);

        peers.last
          ..emitRemoteControlAck('swipe-1')
          ..emitRemoteControlAck(
            'swipe-1',
            error: RemoteControlError.gestureRejected,
          );
        await settle();

        expect(outcome(), RemoteCommandOutcome.confirmed);
      });
    });

    group('its deadline', () {
      const margin = Duration(milliseconds: 30);

      Future<void> withShortMargin() async {
        await bloc.close();
        bloc = WebRtcSessionBloc(
          peerClient: peers,
          signalingClient: signaling,
          iceConfigurations: FakeIceConfigurationSource(),
          remoteCommandMargin: margin,
        );
        await ready();
      }

      Future<void> wait(int milliseconds) async {
        await Future<void>.delayed(Duration(milliseconds: milliseconds));
        await settle();
      }

      test('a swipe gets its own duration on top of the margin', () async {
        await withShortMargin();
        swipe(durationMs: 300);
        await settle();

        await wait(150);
        expect(outcome(), RemoteCommandOutcome.pending);

        await wait(300);
        expect(outcome(), RemoteCommandOutcome.timedOut);
        expect(status().pendingCommands, 0);
      });

      test('behind another swipe it gets that one\'s work too', () async {
        await withShortMargin();
        swipe(durationMs: 300);
        swipe(durationMs: 300);
        await settle();

        // Past the deadline of the first (330 ms), not of the second (630 ms).
        await wait(450);
        expect(status().pendingCommands, 1);
        expect(status().lastCommand!.commandId, 'swipe-2');
        expect(outcome(), RemoteCommandOutcome.pending);

        peers.last.emitRemoteControlAck('swipe-2');
        await settle();
        expect(outcome(), RemoteCommandOutcome.confirmed);
      });

      test('no answer in time is not sent again', () async {
        await withShortMargin();
        swipe(durationMs: 50);
        await settle();

        await wait(200);

        expect(outcome(), RemoteCommandOutcome.timedOut);
        expect(peers.last.sentRemoteControlCommands, hasLength(1));
      });

      test('an answer in time cancels the deadline', () async {
        await withShortMargin();
        swipe(durationMs: 50);
        await settle();

        peers.last.emitRemoteControlAck('swipe-1');
        await settle();
        await wait(200);

        expect(outcome(), RemoteCommandOutcome.confirmed);
      });

      test('an answer after the deadline changes nothing', () async {
        await withShortMargin();
        swipe(durationMs: 50);
        await settle();
        await wait(200);

        peers.last.emitRemoteControlAck('swipe-1');
        await settle();

        expect(outcome(), RemoteCommandOutcome.timedOut);
      });
    });

    group('cleanup', () {
      test('the channel closing takes every pending command with it', () async {
        await ready();
        tap();
        swipe();
        await settle();
        expect(status().pendingCommands, 2);

        peers.last.emitControlChannelState(WebRtcDataChannelState.closed);
        await settle();

        expect(status().pendingCommands, 0);
        expect(outcome(), RemoteCommandOutcome.channelClosed);
      });

      test('the session leaving ACTIVE clears it at once', () async {
        await ready();
        swipe();
        await settle();

        bloc.add(const WebRtcRemoteSessionActivityChanged(null));
        await settle();

        expect(status(), const RemoteControlStatus());
        expect(bloc.state.canSendRemoteControl, isFalse);

        swipe();
        await settle();
        expect(peers.last.sentRemoteControlCommands, hasLength(1));
      });

      test('the assistance ending clears it all', () async {
        await ready();
        swipe();
        await settle();

        bloc.add(const WebRtcSessionTerminated());
        await settle();

        expect(bloc.state, isA<WebRtcIdle>());
        expect(bloc.state.remoteControl, const RemoteControlStatus());
      });
    });

    test('an ack of a replaced channel resolves nothing new', () async {
      await bloc.close();
      bloc = WebRtcSessionBloc(
        peerClient: peers,
        signalingClient: signaling,
        iceConfigurations: FakeIceConfigurationSource(),
        commandIdGenerator: _FixedCommandIds(['swipe-1', 'swipe-1']),
      );
      await ready();
      final replaced = peers.last;
      swipe();
      await settle();

      peers.last.emitPeerState(WebRtcPeerConnectionState.failed);
      await settle();
      await negotiate();
      final current = peers.last;
      current
        ..emitControlChannelState(WebRtcDataChannelState.open)
        ..emitPeerState(WebRtcPeerConnectionState.connected)
        ..emitRemoteVideoTrack();
      await settle();
      swipe();
      await settle();

      replaced.emitRemoteControlAck('swipe-1');
      await settle();
      expect(status().pendingCommands, 1);
      expect(outcome(), RemoteCommandOutcome.pending);

      current.emitRemoteControlAck('swipe-1');
      await settle();
      expect(status().pendingCommands, 0);
      expect(outcome(), RemoteCommandOutcome.confirmed);
    });
  });

  /// The rest is in `webrtc_session_bloc_navigation_test.dart`, on a fake clock.
  group('Back and Home end with their negotiation', () {
    const settleTime = Duration(milliseconds: 20);

    Future<void> ready() async {
      await bloc.close();
      bloc = WebRtcSessionBloc(
        peerClient: peers,
        signalingClient: signaling,
        iceConfigurations: FakeIceConfigurationSource(),
        settleDuration: settleTime,
      );
      await connect();
      bloc.add(const WebRtcRemoteSessionActivityChanged(sessionId));
      await settle();
    }

    test('the assistance ending clears the guard and what is pending', () async {
      await ready();
      bloc.add(const WebRtcRemoteBackRequested(remoteSessionId: sessionId));
      await settle();
      expect(bloc.state.remoteControl.isSettling, isTrue);

      bloc.add(const WebRtcSessionTerminated());
      await settle();

      expect(bloc.state, isA<WebRtcIdle>());
      expect(bloc.state.remoteControl, const RemoteControlStatus());
    });

    test('nothing of it survives into the next assistance', () async {
      await ready();
      bloc.add(const WebRtcRemoteHomeRequested(remoteSessionId: sessionId));
      await settle();

      bloc.add(const WebRtcSessionTerminated());
      await settle();
      await connect();
      bloc.add(const WebRtcRemoteSessionActivityChanged(sessionId));
      await settle();

      final next = bloc.state.remoteControl;
      expect(next.isSettling, isFalse);
      expect(next.pendingCommands, 0);
      expect(next.lastCommand, isNull);

      bloc.add(const WebRtcRemoteBackRequested(remoteSessionId: sessionId));
      await settle();
      expect(peers.last.sentRemoteControlCommands, hasLength(1));
    });

    test('another session replacing this one clears them too', () async {
      await ready();
      bloc.add(const WebRtcRemoteHomeRequested(remoteSessionId: sessionId));
      await settle();

      await negotiate(otherSessionId);

      expect(bloc.state.remoteSessionId, otherSessionId);
      expect(bloc.state.remoteControl.isSettling, isFalse);
      expect(bloc.state.remoteControl.pendingCommands, 0);
    });

    test('a settle time that ends after closing the BLoC is harmless', () async {
      await ready();
      bloc.add(const WebRtcRemoteBackRequested(remoteSessionId: sessionId));
      await settle();

      await bloc.close();
      await Future<void>.delayed(settleTime * 2);

      expect(bloc.isClosed, isTrue);
    });
  });

  group('signaling loss', () {
    test('an incomplete negotiation is cleaned up', () async {
      await negotiate();

      bloc.add(const WebRtcSignalingLost());
      await settle();

      expect(bloc.state, isA<WebRtcIdle>());
      expect(peers.last.isClosed, isTrue);
    });

    test('a connected peer connection is preserved', () async {
      await connect();

      bloc.add(const WebRtcSignalingLost());
      await settle();

      expect(bloc.state, isA<WebRtcConnected>());
      expect(peers.last.isClosed, isFalse);
    });

    test('an interrupted one is preserved too', () async {
      await connect();
      peers.last.emitPeerState(WebRtcPeerConnectionState.disconnected);
      await settle();

      bloc.add(const WebRtcSignalingLost());
      await settle();

      expect(bloc.state, isA<WebRtcInterrupted>());
      expect(peers.last.isClosed, isFalse);
    });

    test('no second offer is created once signaling comes back', () async {
      await connect();
      bloc.add(const WebRtcSignalingLost());
      await settle();

      // Reconnected, rejoined, the tablet is still in the room.
      await negotiate();

      expect(signaling.sentOffers, hasLength(1));
      expect(peers.sessions, hasLength(1));
      expect(bloc.state, isA<WebRtcConnected>());
    });

    test('a new negotiation starts after an incomplete one was dropped', () async {
      await negotiate();
      bloc.add(const WebRtcSignalingLost());
      await settle();

      await negotiate();

      expect(peers.sessions, hasLength(2));
      expect(signaling.sentOffers, hasLength(2));
    });
  });

  group('the assistance ends', () {
    test('everything is closed and both queues are cleared', () async {
      await negotiate();
      // A remote candidate waiting for an answer that will never come.
      signaling.emitIceCandidate(sessionId, 'A');
      await settle();

      bloc.add(const WebRtcSessionTerminated());
      await settle();

      expect(bloc.state, isA<WebRtcIdle>());
      expect(peers.last.isClosed, isTrue);

      // Nothing of the previous negotiation is left to be applied.
      signaling.emitAnswer(sessionId);
      await settle();
      expect(peers.last.appliedAnswers, isEmpty);
      expect(peers.last.addedIceCandidates, isEmpty);
    });

    test('terminating without a negotiation is harmless', () async {
      bloc.add(const WebRtcSessionTerminated());
      await settle();

      expect(bloc.state, isA<WebRtcIdle>());
      expect(peers.sessions, isEmpty);
    });

    test('closing the BLoC releases the peer connection', () async {
      await negotiate();
      final session = peers.last;

      await bloc.close();

      expect(session.isClosed, isTrue);
      // Rebuilt so the tearDown has something to close.
      build();
    });
  });

  group('generations', () {
    test('a negotiation abandoned mid-flight never touches the state', () async {
      final gate = Completer<void>();
      signaling.offerGate = gate.future;
      await negotiate();
      expect(bloc.state, isA<WebRtcOffering>());

      bloc.add(const WebRtcSessionTerminated());
      await settle();
      expect(bloc.state, isA<WebRtcIdle>());
      expect(peers.last.isClosed, isTrue);

      // The relay finally answers, for a negotiation nobody waits for.
      gate.complete();
      await settle();

      expect(bloc.state, isA<WebRtcIdle>());
      expect(signaling.sentIceCandidates, isEmpty);
    });

    test('a peer connection created too late is closed at once', () async {
      final gate = Completer<void>();
      peers.createGate = gate.future;
      bloc.add(const WebRtcNegotiationRequested(sessionId));
      await settle();

      bloc.add(const WebRtcSessionTerminated());
      await settle();
      gate.complete();
      await settle();

      expect(peers.sessions.single.isClosed, isTrue);
      expect(signaling.sentOffers, isEmpty);
      expect(bloc.state, isA<WebRtcIdle>());
    });

    test('a callback of a replaced peer connection is dropped', () async {
      await negotiate();
      final first = peers.last;

      await negotiate(otherSessionId);
      // The old peer connection is closed, and anything it still had to say
      // belongs to a generation nobody listens to.
      first.emitLocalCandidate('OLD');
      await settle();

      expect(
        signaling.sentIceCandidates.map((candidate) => candidate.candidate),
        isNot(contains('OLD')),
      );
      expect(bloc.state.remoteSessionId, otherSessionId);
    });
  });
}
