import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/console/technician_console_coordinator.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/auth/domain/usecases/log_out.dart';
import 'package:remote_control_web/features/auth/domain/usecases/restore_session.dart';
import 'package:remote_control_web/features/auth/domain/usecases/verify_session.dart';
import 'package:remote_control_web/features/auth/presentation/bloc/user_session/user_session_bloc.dart';
import 'package:remote_control_web/features/devices/domain/usecases/load_devices.dart';
import 'package:remote_control_web/features/devices/presentation/bloc/devices/devices_bloc.dart';
import 'package:remote_control_web/features/remote_control/domain/entities/normalized_remote_point.dart';
import 'package:remote_control_web/features/remote_control/domain/entities/remote_control_command.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_ended_by.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/activate_remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/close_remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/create_remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/load_current_remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/load_remote_session.dart';
import 'package:remote_control_web/features/remote_session/presentation/bloc/remote_session/remote_session_bloc.dart';
import 'package:remote_control_web/features/signaling/data/technician_signaling_client_impl.dart';
import 'package:remote_control_web/features/support/domain/usecases/assign_support_request.dart';
import 'package:remote_control_web/features/support/domain/usecases/load_support_requests.dart';
import 'package:remote_control_web/features/support/presentation/bloc/support_requests/support_requests_bloc.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/technician_realtime_status.dart';
import 'package:remote_control_web/features/technician_realtime/presentation/bloc/signaling_join/signaling_join_bloc.dart';
import 'package:remote_control_web/features/technician_realtime/presentation/bloc/technician_realtime/technician_realtime_bloc.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_ice_configuration.dart';
import 'package:remote_control_web/features/webrtc/presentation/bloc/webrtc_session/webrtc_session_bloc.dart';

import '../../support/auth_test_doubles.dart';
import '../../support/console_test_doubles.dart';
import '../../support/realtime_test_doubles.dart';
import '../../support/remote_session_test_doubles.dart';
import '../../support/webrtc_test_doubles.dart';

Future<void> settle() async {
  for (var i = 0; i < 16; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// WEB Prompt 28 — the console tells a temporary loss of the socket from a
/// definitive loss of authorization, on authoritative evidence only, and
/// ends an assistance the backend closed at once and for good.
///
/// What the backend does when an admin deactivates the technician
/// (`docs/backend/REALTIME.md`, "Technician deactivation"): the live session
/// is closed with `SYSTEM`, `remote-session:closed` reaches every tab, then
/// every socket is closed with `io server disconnect`, and from then on every
/// REST call and every handshake answers `401` / `Unauthorized`.
void main() {
  const nextSessionId = '6c3e1f0a-1b2c-4d5e-8f90-a1b2c3d4e5f6';
  const reconnectDelay = Duration(milliseconds: 30);

  late FakeAuthRemoteDataSource auth;
  late InMemoryUserTokenStorage storage;
  late FakeRemoteSessionRepository remoteSessions;
  late InMemoryPendingRemoteSessionCloseStore pendingCloses;
  late FakeSupportRequestRepository supportRequests;
  late FakeDeviceRepository devices;
  late FakeTechnicianRealtimeClient realtime;
  late TechnicianSignalingClientImpl signaling;
  late FakeWebRtcPeerClient peers;

  late UserSessionBloc userSessionBloc;
  late RemoteSessionBloc remoteSessionBloc;
  late TechnicianRealtimeBloc realtimeBloc;
  late SignalingJoinBloc signalingJoinBloc;
  late SupportRequestsBloc supportRequestsBloc;
  late DevicesBloc devicesBloc;
  late WebRtcSessionBloc webRtcSessionBloc;
  late TechnicianConsoleCoordinator coordinator;

  final activeSession = buildRemoteSession(
    status: RemoteSessionStatus.active,
    connectedAt: DateTime.utc(2026, 3, 11, 9, 35, 12),
  );

  setUp(() {
    auth = FakeAuthRemoteDataSource()..checkStatusResponse = technicianSession;
    storage = InMemoryUserTokenStorage()..token = 'stored-user-jwt';
    remoteSessions = FakeRemoteSessionRepository();
    pendingCloses = InMemoryPendingRemoteSessionCloseStore();
    supportRequests = FakeSupportRequestRepository();
    devices = FakeDeviceRepository();
    realtime = FakeTechnicianRealtimeClient();
    signaling = TechnicianSignalingClientImpl(
      transport: realtime,
      ackTimeout: const Duration(milliseconds: 50),
    );
    peers = FakeWebRtcPeerClient();

    final authRepository = AuthRepositoryImpl(
      remoteDataSource: auth,
      tokenStorage: storage,
    );
    userSessionBloc = UserSessionBloc(
      restoreSession: RestoreSession(repository: authRepository),
      logOut: LogOut(repository: authRepository),
      verifySession: VerifySession(repository: authRepository),
    );
    remoteSessionBloc = RemoteSessionBloc(
      loadCurrentRemoteSession: LoadCurrentRemoteSession(
        repository: remoteSessions,
      ),
      createRemoteSession: CreateRemoteSession(repository: remoteSessions),
      activateRemoteSession: ActivateRemoteSession(repository: remoteSessions),
      closeRemoteSession: CloseRemoteSession(repository: remoteSessions),
      loadRemoteSession: LoadRemoteSession(repository: remoteSessions),
      pendingCloseStore: pendingCloses,
      closeRetryDelays: const [Duration(milliseconds: 5)],
    );
    realtimeBloc = TechnicianRealtimeBloc(client: realtime);
    signalingJoinBloc = SignalingJoinBloc(client: realtime);
    supportRequestsBloc = SupportRequestsBloc(
      loadSupportRequests: LoadSupportRequests(repository: supportRequests),
      assignSupportRequest: AssignSupportRequest(repository: supportRequests),
    );
    devicesBloc = DevicesBloc(loadDevices: LoadDevices(repository: devices));
    webRtcSessionBloc = WebRtcSessionBloc(
      peerClient: peers,
      signalingClient: signaling,
      iceConfiguration: const WebRtcIceConfiguration(),
      answerDeadline: const Duration(hours: 1),
    );
    coordinator = TechnicianConsoleCoordinator(
      userSessionBloc: userSessionBloc,
      remoteSessionBloc: remoteSessionBloc,
      technicianRealtimeBloc: realtimeBloc,
      signalingJoinBloc: signalingJoinBloc,
      supportRequestsBloc: supportRequestsBloc,
      devicesBloc: devicesBloc,
      webRtcSessionBloc: webRtcSessionBloc,
      realtimeClient: realtime,
      signalingClient: signaling,
      webRtcRecoveryDelays: List<Duration>.filled(
        TechnicianConsoleCoordinator.maxAutomaticWebRtcRecoveriesPerSession,
        Duration.zero,
      ),
      serverDisconnectReconnectDelays: const [
        reconnectDelay,
        Duration(milliseconds: 60),
      ],
    );
  });

  tearDown(() async {
    await coordinator.dispose();
    await Future.wait([
      userSessionBloc.close(),
      remoteSessionBloc.close(),
      realtimeBloc.close(),
      signalingJoinBloc.close(),
      supportRequestsBloc.close(),
      devicesBloc.close(),
      webRtcSessionBloc.close(),
    ]);
    await signaling.dispose();
    await realtime.dispose();
  });

  Future<void> signIn() async {
    userSessionBloc.add(UserSessionSignedIn(technicianSession));
    await settle();
    coordinator.start();
    await settle();
  }

  Future<void> deliverOffer({String id = remoteSessionId}) async {
    realtime.answerRelayAck({'delivered': true, 'remoteSessionId': id});
    await settle();
  }

  int offers() => realtime.emittedSignaling
      .where((emission) => emission.event == 'webrtc:offer')
      .length;

  Future<void> establish({String id = remoteSessionId}) async {
    peers.last
      ..emitPeerState(WebRtcPeerConnectionState.connected)
      ..emitControlChannelState(WebRtcDataChannelState.open)
      ..emitRemoteVideoTrack();
    await settle();
    webRtcSessionBloc.add(
      WebRtcRemotePictureChanged(remoteSessionId: id, isDisplayed: true),
    );
    await settle();
  }

  Future<void> signInWithWorkingAssistance() async {
    remoteSessions.current = activeSession;
    supportRequests.requests = [buildSupportRequest()];
    realtime.peerJoinedOnJoin = true;
    await signIn();
    realtime.emitConnected();
    await settle();
    await deliverOffer();
    await establish();
    expect(remoteSessionBloc.state, isA<RemoteSessionActive>());
    expect(webRtcSessionBloc.state.canSendRemoteControl, isTrue);
  }

  Future<void> tap({String id = remoteSessionId}) async {
    webRtcSessionBloc.add(
      WebRtcRemoteTapRequested(
        remoteSessionId: id,
        point: const NormalizedRemotePoint(0.5, 0.5),
      ),
    );
    await settle();
  }

  /// The deactivation, server side: the session is CLOSED by SYSTEM, and the
  /// User JWT is refused everywhere from now on.
  void deactivateTechnician() {
    remoteSessions
      ..closedElsewhere(RemoteSessionEndedBy.system)
      ..currentFailure = const AuthFailure();
    auth.checkStatusError = unauthorized;
  }

  void expectAssistanceReleased(FakeWebRtcPeerSession peer) {
    expect(peer.isClosed, isTrue);
    expect(webRtcSessionBloc.state, isA<WebRtcIdle>());
    expect(webRtcSessionBloc.state.canSendRemoteControl, isFalse);
    expect(webRtcSessionBloc.isDrainingLocalIce, isFalse);
    expect(signalingJoinBloc.state, isA<SignalingIdle>());
  }

  Future<void> wait(Duration duration) async {
    await Future<void>.delayed(duration);
    await settle();
  }

  group('a temporary loss of the socket', () {
    test('suspends control, keeps the user and the peer, asks nothing',
        () async {
      await signInWithWorkingAssistance();
      final peer = peers.last;

      realtime.emitReconnecting();
      await settle();

      expect(webRtcSessionBloc.state.canSendRemoteControl, isFalse);
      expect(userSessionBloc.state, isA<UserSessionAuthenticated>());
      expect(peer.isClosed, isFalse);
      expect(auth.checkStatusTokens, isEmpty);

      realtime.emitConnected();
      await settle();
      expect(webRtcSessionBloc.state.canSendRemoteControl, isTrue);
      expect(peers.sessions, hasLength(1));
    });
  });

  group('the server closes the socket', () {
    test('control stops at once, and check-status is asked once', () async {
      await signInWithWorkingAssistance();
      final gate = Completer<void>();
      auth.checkStatusGate = gate.future;

      realtime
        ..emitServerDisconnected()
        ..emitServerDisconnected();
      await settle();

      // Nothing awaited first: no control during the validation.
      expect(webRtcSessionBloc.state.canSendRemoteControl, isFalse);
      await tap();
      expect(peers.last.sentRemoteControlCommands, isEmpty);
      expect(auth.checkStatusTokens, hasLength(1));
      expect(userSessionBloc.state, isA<UserSessionAuthenticated>());
      gate.complete();
      await settle();
    });

    test('a valid session: connects again, same peer, control after REST',
        () async {
      await signInWithWorkingAssistance();
      final peer = peers.last;
      final connectsBefore = realtime.connectCount;

      realtime.emitServerDisconnected();
      await settle();
      expect(userSessionBloc.state, isA<UserSessionAuthenticated>());
      // Not at once: check-status answers first in the normal case.
      expect(realtime.connectCount, connectsBefore);

      await wait(reconnectDelay * 2);
      expect(realtime.connectCount, connectsBefore + 1);

      realtime.emitConnected();
      await settle();
      expect(webRtcSessionBloc.state.canSendRemoteControl, isTrue);
      expect(peer.isClosed, isFalse);
      expect(peers.sessions, hasLength(1));
      expect(offers(), 1);
    });

    for (final (label, error) in [
      ('an unreachable backend', networkDown),
      ('a timeout', networkDown),
      ('a 503', serviceUnavailable),
      ('a 403', forbidden),
    ]) {
      test('$label is not a revocation: the user stays, the socket retries',
          () async {
        await signInWithWorkingAssistance();
        final peer = peers.last;
        auth.checkStatusError = error;
        final connectsBefore = realtime.connectCount;

        realtime.emitServerDisconnected();
        await wait(reconnectDelay * 2);

        expect(userSessionBloc.state, isA<UserSessionAuthenticated>());
        expect(storage.token, isNotNull);
        expect(realtime.connectCount, connectsBefore + 1);
        expect(peer.isClosed, isFalse);
        expect(webRtcSessionBloc.state.canSendRemoteControl, isFalse);
      });
    }

    test('a peer that failed meanwhile is offered again once back', () async {
      await signInWithWorkingAssistance();
      final offersBefore = offers();

      realtime.emitServerDisconnected();
      await settle();
      peers.last.emitPeerState(WebRtcPeerConnectionState.failed);
      await settle();
      // No room: nothing can be offered yet.
      expect(offers(), offersBefore);

      await wait(reconnectDelay * 2);
      realtime.emitConnected();
      await settle();

      expect(offers(), offersBefore + 1);
      expect(peers.sessions, hasLength(2));
      expect(userSessionBloc.state, isA<UserSessionAuthenticated>());
    });

    test('REST takes its time: nothing usable meanwhile, then 401 signs out',
        () async {
      await signInWithWorkingAssistance();
      final peer = peers.last;
      final gate = Completer<void>();
      auth
        ..checkStatusGate = gate.future
        ..checkStatusError = unauthorized;

      realtime.emitServerDisconnected();
      await settle();
      expect(userSessionBloc.state, isA<UserSessionAuthenticated>());
      expect(webRtcSessionBloc.state.canSendRemoteControl, isFalse);

      gate.complete();
      await settle();
      expect(userSessionBloc.state, isA<UserSessionUnauthenticated>());
      expectAssistanceReleased(peer);
    });

    test('the handshake that follows refuses a revoked token', () async {
      await signInWithWorkingAssistance();
      auth.checkStatusError = networkDown;

      realtime.emitServerDisconnected();
      await wait(reconnectDelay * 2);
      realtime.emitAuthenticationError();
      await settle();

      expect(userSessionBloc.state, isA<UserSessionUnauthenticated>());
      expect(storage.token, isNull);
    });

    test('closing again and again never becomes a reconnection loop',
        () async {
      await signIn();
      realtime.emitConnected();
      await settle();
      final connectsBefore = realtime.connectCount;

      realtime.emitServerDisconnected();
      await wait(reconnectDelay * 2);
      realtime.emitConnected();
      await settle();
      realtime.emitServerDisconnected();
      await wait(reconnectDelay);
      // The second close waits longer than the first.
      expect(realtime.connectCount, connectsBefore + 1);
      await wait(const Duration(milliseconds: 60));
      expect(realtime.connectCount, connectsBefore + 2);
      // One verification per close, never more.
      expect(auth.checkStatusTokens, hasLength(2));
    });

    test('disposed while waiting to reconnect: nothing fires', () async {
      await signIn();
      realtime.emitConnected();
      await settle();
      final connectsBefore = realtime.connectCount;

      realtime.emitServerDisconnected();
      await settle();
      await coordinator.dispose();
      await wait(reconnectDelay * 3);

      expect(realtime.connectCount, connectsBefore);
    });
  });

  group('administrative revocation', () {
    test('ACTIVE session: CLOSED first, then the server closes the socket',
        () async {
      await signInWithWorkingAssistance();
      final peer = peers.last;
      deactivateTechnician();

      realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
      await settle();
      // The assistance ends on the event itself, before any REST answer.
      expect(remoteSessionBloc.state.hasLiveSession, isFalse);
      expect(peer.isClosed, isTrue);

      realtime.emitServerDisconnected();
      await wait(reconnectDelay * 2);

      final state = userSessionBloc.state;
      expect(state, isA<UserSessionUnauthenticated>());
      expect(
        (state as UserSessionUnauthenticated).notice,
        contains(kSignedOutAssistanceEndedBySystemNotice),
      );
      expect(storage.token, isNull);
      expect(realtime.disconnectCount, greaterThanOrEqualTo(1));
      expect(remoteSessionBloc.state, isA<RemoteSessionInitial>());
      expectAssistanceReleased(peer);
      // Signed out: no reconnection is attempted with the revoked token.
      expect(realtime.connectCount, 1);
    });

    test('ACTIVE session: the socket closes first and CLOSED is lost',
        () async {
      await signInWithWorkingAssistance();
      final peer = peers.last;
      deactivateTechnician();

      realtime.emitServerDisconnected();
      await settle();

      final state = userSessionBloc.state as UserSessionUnauthenticated;
      expect(
        state.notice,
        '$kSessionRevokedNotice $kSignedOutAssistanceStoppedNotice',
      );
      expectAssistanceReleased(peer);
      expect(realtime.connectCount, 1);
    });

    test('no assistance: detected without any action of the user', () async {
      await signIn();
      realtime.emitConnected();
      await settle();
      auth.checkStatusError = unauthorized;

      realtime.emitServerDisconnected();
      await settle();

      expect(
        userSessionBloc.state,
        const UserSessionUnauthenticated(notice: kSessionRevokedNotice),
      );
      expect(storage.token, isNull);
    });

    test('a 401 from any REST read ends it too', () async {
      await signInWithWorkingAssistance();
      final peer = peers.last;
      deactivateTechnician();

      remoteSessionBloc.add(const RemoteSessionRefreshRequested());
      await settle();

      expect(userSessionBloc.state, isA<UserSessionUnauthenticated>());
      expectAssistanceReleased(peer);
    });
  });

  group('SYSTEM close without revocation', () {
    test('ends WebRTC and control, says so, and nothing renegotiates',
        () async {
      await signInWithWorkingAssistance();
      final peer = peers.last;
      final offersBefore = offers();
      remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);

      realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
      await settle();
      // A late callback of the old peer connection.
      peer.emitPeerState(WebRtcPeerConnectionState.failed);
      await wait(const Duration(milliseconds: 20));

      expect(userSessionBloc.state, isA<UserSessionAuthenticated>());
      final ended = remoteSessionBloc.state as RemoteSessionIdle;
      expect(ended.notice, kRemoteSessionEndedBySystemNotice);
      expect(ended.endedBy, RemoteSessionEndedBy.system);
      expect(ended.endedAt, isNotNull);
      expectAssistanceReleased(peer);
      expect(offers(), offersBefore);
      expect(peers.sessions, hasLength(1));

      // Nor after a reconnection.
      realtime
        ..emitReconnecting()
        ..emitConnected();
      await settle();
      expect(offers(), offersBefore);
      expect(realtime.joinedSessionIds, [remoteSessionId]);
    });

    test('an old offer ACK and old ICE of the closed session do nothing',
        () async {
      await signInWithWorkingAssistance();
      remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);
      realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
      await settle();
      final sessionsBefore = peers.sessions.length;

      await deliverOffer();
      realtime
        ..emitSignalingEvent('webrtc:answer', {
          'remoteSessionId': remoteSessionId,
          'sdp': 'v=0 late answer',
        })
        ..emitSignalingEvent('webrtc:ice-candidate', {
          'remoteSessionId': remoteSessionId,
          'candidate': 'candidate:late',
          'sdpMid': '0',
          'sdpMLineIndex': 0,
        });
      await settle();

      expect(peers.sessions, hasLength(sessionsBefore));
      expect(peers.last.appliedAnswers, isEmpty);
      expect(peers.last.addedIceCandidates, isEmpty);
      expect(webRtcSessionBloc.state, isA<WebRtcIdle>());
    });

    test('duplicated CLOSED events change nothing more', () async {
      await signInWithWorkingAssistance();
      remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);

      realtime
        ..emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM')
        ..emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
      await settle();

      expect(remoteSessionBloc.state.hasLiveSession, isFalse);
      expect(peers.sessions, hasLength(1));
      expect(userSessionBloc.state, isA<UserSessionAuthenticated>());
    });

    test('lost while the socket was down: the reconnection read ends it',
        () async {
      await signInWithWorkingAssistance();
      final peer = peers.last;
      realtime.emitReconnecting();
      await settle();
      remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);

      realtime.emitConnected();
      await settle();

      final ended = remoteSessionBloc.state as RemoteSessionIdle;
      expect(ended.notice, kRemoteSessionEndedBySystemNotice);
      expect(ended.endedBy, RemoteSessionEndedBy.system);
      expectAssistanceReleased(peer);
    });

    test('a peer failure before CLOSED is not renegotiated after it',
        () async {
      await signInWithWorkingAssistance();
      final peer = peers.last;
      final offersBefore = offers();
      // REST still lists the session while the recovery reads it…
      final gate = Completer<void>();
      remoteSessions.currentGate = gate.future;
      peer.emitPeerState(WebRtcPeerConnectionState.failed);
      await settle();

      // …and the backend closes it meanwhile.
      remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);
      realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
      await settle();
      remoteSessions.currentGate = null;
      gate.complete();
      await wait(const Duration(milliseconds: 20));

      expect(offers(), offersBefore);
      expect(remoteSessionBloc.state.hasLiveSession, isFalse);
    });
  });

  group('FINALIZAR and revocation', () {
    test('FINALIZAR during a temporary disconnection is never undone',
        () async {
      await signInWithWorkingAssistance();
      final peer = peers.last;
      remoteSessions.closeFailure = const NetworkFailure();
      realtime.emitServerDisconnected();
      await settle();

      remoteSessionBloc.add(const RemoteSessionCloseRequested());
      await settle();
      expectAssistanceReleased(peer);

      // The socket comes back and the backend still lists it ACTIVE.
      await wait(reconnectDelay * 2);
      realtime.emitConnected();
      await settle();

      expect(remoteSessionBloc.state, isA<RemoteSessionEnding>());
      expect(remoteSessionBloc.state.hasLiveSession, isFalse);
      expect(peers.sessions, hasLength(1));
      expect(pendingCloses.ids, {remoteSessionId});
    });

    test('a close pending when the token is revoked is kept and said so',
        () async {
      await signInWithWorkingAssistance();
      remoteSessions.closeFailure = const NetworkFailure();
      remoteSessionBloc.add(const RemoteSessionCloseRequested());
      await settle();
      expect(remoteSessionBloc.state, isA<RemoteSessionEnding>());

      auth.checkStatusError = unauthorized;
      realtime.emitServerDisconnected();
      await settle();

      final state = userSessionBloc.state as UserSessionUnauthenticated;
      expect(state.notice, '$kSessionRevokedNotice $kSignedOutPendingCloseNotice');
      // Not dropped silently: it is still written down.
      expect(pendingCloses.ids, {remoteSessionId});
    });

    test('after signing in again the pending close is confirmed, and the '
        'session never comes back', () async {
      await signInWithWorkingAssistance();
      remoteSessions.closeFailure = const NetworkFailure();
      remoteSessionBloc.add(const RemoteSessionCloseRequested());
      await settle();
      auth.checkStatusError = unauthorized;
      realtime.emitServerDisconnected();
      await settle();
      expect(userSessionBloc.state, isA<UserSessionUnauthenticated>());

      // Reactivated, a new login. The backend still holds the session (the
      // close never arrived) and answers the retried close idempotently.
      auth.checkStatusError = null;
      storage.token = 'new-login-jwt';
      remoteSessions.closeFailure = null;
      remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);
      remoteSessions.current = activeSession;
      userSessionBloc.add(UserSessionSignedIn(technicianSession));
      await settle();
      await settle();

      expect(remoteSessionBloc.state.hasLiveSession, isFalse);
      expect(pendingCloses.ids, isEmpty);
      expect(remoteSessions.closedIds.last, remoteSessionId);
      final ended = remoteSessionBloc.state as RemoteSessionIdle;
      expect(ended.notice, kRemoteSessionFinishedNotice);
      expect(ended.endedBy, RemoteSessionEndedBy.system);
    });
  });

  group('signaling after the end', () {
    test('a join ACK that arrives after the session ended is ignored',
        () async {
      remoteSessions.current = activeSession;
      realtime.peerJoinedOnJoin = true;
      await signIn();
      final gate = Completer<void>();
      realtime.joinGate = gate.future;
      realtime.emitConnected();
      await settle();
      expect(signalingJoinBloc.state, isA<SignalingJoining>());

      remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);
      realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
      await settle();
      gate.complete();
      await settle();

      expect(signalingJoinBloc.state, isA<SignalingIdle>());
      expect(peers.sessions, isEmpty);
      expect(offers(), 0);
      expect(remoteSessionBloc.state.hasLiveSession, isFalse);
    });

    test('the ACK of the previous session does not interfere with the next',
        () async {
      remoteSessions.current = activeSession;
      realtime.peerJoinedOnJoin = true;
      await signIn();
      final gate = Completer<void>();
      realtime.joinGate = gate.future;
      realtime.emitConnected();
      await settle();

      // Closed; a new assistance is created before the old ACK arrives.
      remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);
      realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
      await settle();
      remoteSessions.createResponse = buildRemoteSession(id: nextSessionId);
      remoteSessionBloc.add(const RemoteSessionCreateRequested(requestId));
      await settle();
      gate.complete();
      await settle();

      expect(signalingJoinBloc.state, isA<SignalingJoined>());
      expect(signalingJoinBloc.state.remoteSessionId, nextSessionId);
      expect(peers.sessions, hasLength(1));
      expect(peers.last.remoteSessionId, nextSessionId);
    });
  });

  group('after the revocation', () {
    Future<FakeWebRtcPeerSession> revoke() async {
      await signInWithWorkingAssistance();
      final peer = peers.last;
      deactivateTechnician();
      realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
      await settle();
      realtime.emitServerDisconnected();
      await settle();
      expect(userSessionBloc.state, isA<UserSessionUnauthenticated>());
      return peer;
    }

    /// The admin reactivated the account and the technician logs in again.
    Future<void> logInAgain() async {
      auth.checkStatusError = null;
      remoteSessions.currentFailure = null;
      storage.token = 'new-login-jwt';
      userSessionBloc.add(UserSessionSignedIn(technicianSession));
      await settle();
      realtime.emitConnected();
      await settle();
    }

    test('reauthentication connects again and the old session stays CLOSED',
        () async {
      await revoke();
      final connectsBefore = realtime.connectCount;

      await logInAgain();

      expect(userSessionBloc.state, isA<UserSessionAuthenticated>());
      expect(realtime.connectCount, connectsBefore + 1);
      expect(remoteSessionBloc.state.hasLiveSession, isFalse);
    });

    test('a stale answer still listing the old session never reopens it',
        () async {
      await revoke();
      // A read that predates the close, as a misbehaving cache would serve.
      remoteSessions.current = activeSession;

      await logInAgain();

      expect(remoteSessionBloc.state.hasLiveSession, isFalse);
      expect(peers.sessions, hasLength(1));
    });

    test('a new assistance: new session, new peer, control works', () async {
      final oldPeer = await revoke();
      await logInAgain();

      remoteSessions.createResponse = buildRemoteSession(id: nextSessionId);
      remoteSessionBloc.add(const RemoteSessionCreateRequested(requestId));
      await settle();
      await deliverOffer(id: nextSessionId);
      await establish(id: nextSessionId);
      // The tablet answered and the backend activated it.
      await settle();

      expect(peers.sessions, hasLength(2));
      expect(peers.last.remoteSessionId, nextSessionId);
      expect(oldPeer.isClosed, isTrue);
      expect(remoteSessionBloc.state.session?.id, nextSessionId);
      expect(remoteSessionBloc.state, isA<RemoteSessionActive>());
      expect(webRtcSessionBloc.state.canSendRemoteControl, isTrue);

      await tap(id: nextSessionId);
      expect(peers.last.sentRemoteControlCommands, hasLength(1));
      expect(
        peers.last.sentRemoteControlCommands.single.kind,
        RemoteCommandKind.tap,
      );
      expect(oldPeer.sentRemoteControlCommands, isEmpty);
    });
  });

  test('two consecutive sessions: nothing of the first reaches the second',
      () async {
    await signInWithWorkingAssistance();
    final first = peers.last;
    remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);
    realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
    await settle();

    remoteSessions.createResponse = buildRemoteSession(id: nextSessionId);
    remoteSessionBloc.add(const RemoteSessionCreateRequested(requestId));
    await settle();
    // Late callbacks of the first peer connection.
    first
      ..emitPeerState(WebRtcPeerConnectionState.failed)
      ..emitLocalCandidate('old');
    await deliverOffer(id: nextSessionId);
    await establish(id: nextSessionId);

    expect(remoteSessionBloc.state.session?.id, nextSessionId);
    expect(webRtcSessionBloc.state.remoteSessionId, nextSessionId);
    expect(webRtcSessionBloc.state.isConnected, isTrue);
    expect(
      realtime.emittedSignaling.where(
        (emission) =>
            emission.event == 'webrtc:ice-candidate' &&
            emission.payload['remoteSessionId'] == remoteSessionId &&
            emission.payload['candidate'] == 'old',
      ),
      isEmpty,
    );
    expect(realtimeBloc.state, isA<TechnicianRealtimeConnected>());
  });
}
