import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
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
import 'package:remote_control_web/features/technician_realtime/presentation/bloc/signaling_join/signaling_join_bloc.dart';
import 'package:remote_control_web/features/technician_realtime/presentation/bloc/technician_realtime/technician_realtime_bloc.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/ice_configuration_answer.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';
import 'package:remote_control_web/features/webrtc/domain/services/remote_session_ice_configurations.dart';
import 'package:remote_control_web/features/webrtc/presentation/bloc/webrtc_session/webrtc_session_bloc.dart';

import '../../support/auth_test_doubles.dart';
import '../../support/console_test_doubles.dart';
import '../../support/ice_configuration_test_doubles.dart';
import '../../support/realtime_test_doubles.dart';
import '../../support/remote_session_test_doubles.dart';
import '../../support/webrtc_test_doubles.dart';

const _delays = TechnicianConsoleCoordinator.defaultWebRtcRecoveryDelays;
const _otherSessionId = '9a0f3d1b-4c88-4e64-8f2a-5c7e8b103d1b';

/// The whole console with the production times, on a clock the test moves.
/// Everything is real but the transports: HTTP, Socket.IO and WebRTC.
class _Console {
  _Console(this.time) {
    final authRepository = AuthRepositoryImpl(
      remoteDataSource: auth,
      tokenStorage: storage,
    );
    signaling = TechnicianSignalingClientImpl(transport: realtime);
    user = UserSessionBloc(
      restoreSession: RestoreSession(repository: authRepository),
      logOut: LogOut(repository: authRepository),
      verifySession: VerifySession(repository: authRepository),
    );
    session = RemoteSessionBloc(
      loadCurrentRemoteSession: LoadCurrentRemoteSession(repository: rest),
      createRemoteSession: CreateRemoteSession(repository: rest),
      activateRemoteSession: ActivateRemoteSession(repository: rest),
      closeRemoteSession: CloseRemoteSession(repository: rest),
      loadRemoteSession: LoadRemoteSession(repository: rest),
      pendingCloseStore: InMemoryPendingRemoteSessionCloseStore(),
    );
    realtimeBloc = TechnicianRealtimeBloc(client: realtime);
    join = SignalingJoinBloc(client: realtime);
    final requests = FakeSupportRequestRepository()
      ..requests = [buildSupportRequest()];
    supportRequests = SupportRequestsBloc(
      loadSupportRequests: LoadSupportRequests(repository: requests),
      assignSupportRequest: AssignSupportRequest(repository: requests),
    );
    devices = DevicesBloc(
      loadDevices: LoadDevices(repository: FakeDeviceRepository()),
    );
    ice.onRequest = (id, request) =>
        IceConfigurationIssued(issuedTurn(id, request));
    webRtc = WebRtcSessionBloc(
      peerClient: peers,
      signalingClient: signaling,
      iceConfigurations: RemoteSessionIceConfigurations(
        repository: ice,
        clock: () => time.elapsed,
        wallClock: () => DateTime.utc(2026, 12, 15).add(time.elapsed),
      ),
      clock: () => time.elapsed,
    );
    webRtc.stream.listen(states.add);
    coordinator = TechnicianConsoleCoordinator(
      userSessionBloc: user,
      remoteSessionBloc: session,
      technicianRealtimeBloc: realtimeBloc,
      signalingJoinBloc: join,
      supportRequestsBloc: supportRequests,
      devicesBloc: devices,
      webRtcSessionBloc: webRtc,
      realtimeClient: realtime,
      signalingClient: signaling,
    );
  }

  final FakeAsync time;
  final auth = FakeAuthRemoteDataSource()
    ..checkStatusResponse = technicianSession;
  final storage = InMemoryUserTokenStorage()..token = 'stored-user-jwt';
  final rest = FakeRemoteSessionRepository();
  final realtime = FakeTechnicianRealtimeClient()..peerJoinedOnJoin = true;
  final peers = FakeWebRtcPeerClient();
  final ice = FakeIceConfigurationRepository();
  final List<WebRtcSessionState> states = [];

  late final TechnicianSignalingClientImpl signaling;
  late final UserSessionBloc user;
  late final RemoteSessionBloc session;
  late final TechnicianRealtimeBloc realtimeBloc;
  late final SignalingJoinBloc join;
  late final SupportRequestsBloc supportRequests;
  late final DevicesBloc devices;
  late final WebRtcSessionBloc webRtc;
  late final TechnicianConsoleCoordinator coordinator;

  void run() {
    for (var i = 0; i < 12; i++) {
      time.elapse(Duration.zero);
    }
  }

  void wait(Duration duration) {
    time.elapse(duration);
    run();
  }

  int get offers => realtime.emittedSignaling
      .where((emission) => emission.event == 'webrtc:offer')
      .length;

  int get openPeers => peers.sessions.where((peer) => !peer.isClosed).length;

  WebRtcSessionState get state => webRtc.state;
  WebRtcFailed get failure => state as WebRtcFailed;

  void signIn({RemoteSessionStatus status = RemoteSessionStatus.active}) {
    rest.current = buildRemoteSession(
      status: status,
      connectedAt: status == RemoteSessionStatus.active
          ? DateTime.utc(2026, 3, 11, 9, 35, 12)
          : null,
    );
    user.add(UserSessionSignedIn(technicianSession));
    run();
    coordinator.start();
    run();
    realtime.emitConnected();
    run();
  }

  void relayAndAnswer([String id = remoteSessionId]) {
    realtime
      ..answerRelayAck({'delivered': true, 'remoteSessionId': id})
      ..emitSignalingEvent('webrtc:answer', {
        'remoteSessionId': id,
        'from': 'DEVICE',
        'sdp': 'v=0 answer',
      });
    run();
  }

  void establish() {
    peers.last
      ..emitPeerState(WebRtcPeerConnectionState.connected)
      ..emitControlChannelState(WebRtcDataChannelState.open)
      ..emitRemoteVideoTrack();
    run();
  }

  void signInWithWorkingAssistance() {
    signIn();
    relayAndAnswer();
    establish();
    expect(state.canSendRemoteNavigation, isTrue);
  }

  void losePeer() {
    peers.last.emitPeerState(WebRtcPeerConnectionState.failed);
    run();
  }

  void iceAnswers(IceConfigurationAnswer answer) =>
      ice.onRequest = (_, _) => answer;

  void iceIssues() =>
      ice.onRequest = (id, request) =>
          IceConfigurationIssued(issuedTurn(id, request));

  /// Nothing is asked for, offered or kept alive from here on.
  void expectOver() {
    final requests = ice.requests.length;
    final offersBefore = offers;
    expect(openPeers, 0);
    expect(ice.inFlight, 0);
    wait(const Duration(minutes: 10));
    expect(ice.requests, hasLength(requests));
    expect(offers, offersBefore);
    expect(openPeers, 0);
    expect(state, isA<WebRtcIdle>());
  }

  void dispose() {
    unawaited(coordinator.dispose());
    for (final bloc in [
      user,
      session,
      realtimeBloc,
      join,
      supportRequests,
      devices,
      webRtc,
    ]) {
      bloc.close();
    }
    unawaited(signaling.dispose());
    unawaited(realtime.dispose());
    run();
  }
}

void main() {
  final log = <String>[];
  setUpAll(
    () =>
        debugPrint = (String? message, {int? wrapWidth}) =>
            log.add(message ?? ''),
  );
  tearDownAll(() => debugPrint = debugPrintThrottled);
  setUp(log.clear);

  void onClock(void Function(_Console c) body) => fakeAsync((time) {
    final console = _Console(time);
    body(console);
    console.dispose();
    expect(
      time.pendingTimers.where(
        (timer) =>
            timer.duration != TechnicianSignalingClientImpl.defaultAckTimeout,
      ),
      isEmpty,
    );
    // In every one of them, whatever happened.
    expect(console.ice.maxInFlight, lessThanOrEqualTo(1));
    final relayed = console.realtime.emittedSignaling.join('\n');
    for (final secret in ['credential-secret', 'username-secret', turnHost]) {
      expect(log.join('\n'), isNot(contains(secret)));
      expect(relayed, isNot(contains(secret)));
      expect(console.states.join('\n'), isNot(contains(secret)));
    }
  });

  const unavailable = IceConfigurationUnavailable();

  group('every peer connection has the configuration of its session', () {
    test('the first one: asked once the session, the room and the tablet are '
        'there', () {
      onClock((c) {
        c.realtime.peerJoinedOnJoin = false;
        c.signIn(status: RemoteSessionStatus.connecting);
        expect(c.ice.requests, isEmpty);

        c.realtime.emitPeerJoined(remoteSessionId);
        c.run();
        expect(c.ice.requests, [remoteSessionId]);
        expect(c.peers.configurations, [turnConfiguration(1)]);
        c
          ..relayAndAnswer()
          ..establish();
        expect(c.offers, 1);
        expect(c.rest.activatedIds, [remoteSessionId]);
      });
    });

    test('a connection that works asks for nothing more, however long', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.wait(const Duration(hours: 5));
        expect(c.ice.requests, hasLength(1));
        expect(c.peers.sessions, hasLength(1));
        expect(c.openPeers, 1);
        expect(c.state.canSendRemoteNavigation, isTrue);
      });
    });

    test('90 minutes later the Wi-Fi drops: REST, then new credentials, then '
        'one offer', () {
      onClock((c) {
        c.ice.onRequest = (id, request) => IceConfigurationIssued(
          issuedTurn(id, request, ttl: const Duration(minutes: 5)),
        );
        c
          ..signInWithWorkingAssistance()
          ..wait(const Duration(minutes: 90));
        expect(c.openPeers, 1);

        // This browser and its socket go together, and come back.
        c.realtime.emitReconnecting();
        c
          ..losePeer()
          ..wait(const Duration(seconds: 8));
        final reads = c.rest.currentCount;
        c.realtime.emitConnected();
        c.run();

        expect(c.rest.currentCount, greaterThan(reads));
        expect(c.ice.requests, hasLength(2));
        expect(c.peers.configurations.last, turnConfiguration(2));
        expect(c.openPeers, 1);
        c
          ..relayAndAnswer()
          ..establish();
        expect(c.state.canSendRemoteNavigation, isTrue);
        expect(c.offers, 2);
        expect(c.rest.createdSupportRequestIds, isEmpty);
      });
    });

    test('another session never gets the credentials of the previous one', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.iceAnswers(unavailable);
        c.rest.current = buildRemoteSession(id: _otherSessionId);
        c.session.add(const RemoteSessionRefreshRequested());
        c.run();
        expect(c.ice.requests.last, _otherSessionId);
        expect(c.state, isA<WebRtcFailed>());
        expect(c.openPeers, 0);
        expect(c.peers.sessions, hasLength(1));
      });
    });
  });

  group('the backend cannot give it', () {
    test('503: the recovery that already exists, REST first, and it connects '
        'when the backend answers', () {
      onClock((c) {
        c
          ..iceAnswers(unavailable)
          ..signIn();
        // At once and 0 s later: both failed already.
        expect(c.ice.requests, hasLength(2));
        expect(c.failure.lacksIceConfiguration, isTrue);
        expect(c.failure.isRecoveryScheduled, isTrue);
        final reads = c.rest.currentCount;

        c.iceIssues();
        c.wait(_delays[1]);
        expect(c.rest.currentCount, reads + 1);
        expect(c.ice.requests, hasLength(3));
        c
          ..relayAndAnswer()
          ..establish();
        expect(c.offers, 1);
        expect(c.peers.sessions, hasLength(1));
        expect(c.state.canSendRemoteNavigation, isTrue);
      });
    });

    test('for good: five requests in all, then nothing until REINTENTAR', () {
      onClock((c) {
        c
          ..iceAnswers(unavailable)
          ..signIn()
          ..wait(const Duration(minutes: 30));
        expect(c.ice.requests, hasLength(1 + _delays.length));
        expect(c.failure.isRecoveryScheduled, isFalse);
        expect(c.failure.canRetryConnection, isTrue);
        expect(c.peers.sessions, isEmpty);
        expect(c.offers, 0);
        // The assistance is as authorized as it was.
        expect(c.session.state.hasLiveSession, isTrue);
        expect(c.rest.closedIds, isEmpty);

        c.iceIssues();
        c.webRtc.add(const WebRtcConnectionRetryRequested(remoteSessionId));
        c.run();
        expect(c.ice.requests, hasLength(2 + _delays.length));
        expect(c.offers, 1);
      });
    });

    test('a request that hangs: bounded, and the schedule goes on', () {
      onClock((c) {
        c.ice.isHolding = true;
        c.signIn();
        expect(c.state, isA<WebRtcConfiguring>());
        c.wait(RemoteSessionIceConfigurations.defaultTimeout);
        expect(c.ice.requests, hasLength(2));
        expect(c.ice.cancelledCount, 1);
        c.iceIssues();
        c.ice.release();
        c.run();
        expect(c.offers, 1);
        expect(c.openPeers, 1);
      });
    });

    test('429: no request before the backend said so', () {
      onClock((c) {
        c
          ..iceAnswers(
            const IceConfigurationUnavailable(retryAfter: Duration(seconds: 3)),
          )
          ..signIn();
        expect(c.ice.requests, hasLength(1));
        expect(c.state, isA<WebRtcConfiguring>());
        c.iceIssues();
        c.wait(const Duration(milliseconds: 2999));
        expect(c.ice.requests, hasLength(1));
        c.wait(const Duration(milliseconds: 1));
        expect(c.ice.requests, hasLength(2));
        expect(c.offers, 1);
      });
    });

    test('during a recovery, with credentials still valid: they are used', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.iceAnswers(unavailable);
        c.wait(const Duration(minutes: 20));
        c.losePeer();
        expect(c.ice.requests, hasLength(2));
        expect(c.peers.configurations, [
          turnConfiguration(1),
          turnConfiguration(1),
        ]);
        c
          ..relayAndAnswer()
          ..establish();
        expect(c.state.canSendRemoteNavigation, isTrue);
      });
    });

    test('during a recovery, with credentials that expired: they are not', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.iceAnswers(unavailable);
        c.wait(const Duration(minutes: 59));
        c.losePeer();
        expect(c.peers.sessions, hasLength(1));
        expect(c.state, isA<WebRtcFailed>());
      });
    });
  });

  group('the backend refuses it', () {
    test('409: the session is read again, and the assistance ends', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.ice.onRequest = (_, _) {
          // Closed between the read of the recovery and this request, and the
          // realtime notice was lost.
          c.rest.current = null;
          return const IceConfigurationRefused(
            IceConfigurationRefusal.sessionClosed,
          );
        };
        c.losePeer();
        expect(c.session.state.hasLiveSession, isFalse);
        expect(c.peers.sessions, hasLength(1));
        expect(c.user.state, isA<UserSessionAuthenticated>());
        c.expectOver();
      });
    });

    for (final refusal in [
      IceConfigurationRefusal.notFound,
      IceConfigurationRefusal.sessionClosed,
      IceConfigurationRefusal.rejected,
    ]) {
      test('${refusal.name} with REST still showing the session: read once, '
          'not insisted on, and never connected without it', () {
        onClock((c) {
          c
            ..iceAnswers(IceConfigurationRefused(refusal))
            ..signIn();
          final reads = c.rest.currentCount;
          expect(c.ice.requests, hasLength(1));
          expect(c.failure.iceRefusal, refusal);
          expect(c.failure.isRecoveryScheduled, isFalse);
          expect(c.failure.canRetryConnection, isTrue);
          c.wait(const Duration(minutes: 10));
          expect(c.rest.currentCount, reads);
          expect(c.ice.requests, hasLength(1));
          expect(c.peers.sessions, isEmpty);
          expect(c.auth.checkStatusTokens, isEmpty);
          expect(c.user.state, isA<UserSessionAuthenticated>());
        });
      });
    }

    test('401 of a technician who was revoked: signed out, once', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c
          ..auth.checkStatusError = unauthorized
          ..iceAnswers(
            const IceConfigurationRefused(IceConfigurationRefusal.unauthorized),
          )
          ..losePeer();
        expect(c.user.state, isA<UserSessionUnauthenticated>());
        expect(
          (c.user.state as UserSessionUnauthenticated).notice,
          startsWith(kSessionRevokedNotice),
        );
        expect(c.storage.token, isNull);
        expect(c.auth.checkStatusTokens, hasLength(1));
        c.expectOver();
        expect(c.auth.checkStatusTokens, hasLength(1));
      });
    });

    test('401 with a session that is good: the token is renewed, and the next '
        'attempt uses it', () {
      onClock((c) {
        c.ice.onRequest = (id, request) => request == 1
            ? const IceConfigurationRefused(
                IceConfigurationRefusal.unauthorized,
              )
            : IceConfigurationIssued(issuedTurn(id, request));
        c.signIn();
        expect(c.user.state, isA<UserSessionAuthenticated>());
        expect(c.auth.checkStatusTokens, ['stored-user-jwt']);
        expect(c.storage.token, technicianSession.token);
        expect(c.ice.requests, hasLength(2));
        expect(c.offers, 1);
      });
    });

    test('401 every time with a session that is good: bounded, and no login '
        'loop', () {
      onClock((c) {
        c
          ..iceAnswers(
            const IceConfigurationRefused(IceConfigurationRefusal.unauthorized),
          )
          ..signIn()
          ..wait(const Duration(minutes: 30));
        expect(c.ice.requests, hasLength(1 + _delays.length));
        expect(c.user.state, isA<UserSessionAuthenticated>());
        expect(c.peers.sessions, isEmpty);
      });
    });

    test('403 with the console access withdrawn: out, with its reason', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c
          ..auth.checkStatusResponse = plainUserSession
          ..iceAnswers(
            const IceConfigurationRefused(IceConfigurationRefusal.forbidden),
          )
          ..losePeer();
        expect(c.user.state, isA<UserSessionUnauthenticated>());
        c.expectOver();
      });
    });

    test('403 and everything else in order: not insisted on', () {
      onClock((c) {
        c
          ..iceAnswers(
            const IceConfigurationRefused(IceConfigurationRefusal.forbidden),
          )
          ..signIn()
          ..wait(const Duration(minutes: 10));
        expect(c.ice.requests, hasLength(1));
        expect(c.auth.checkStatusTokens, hasLength(1));
        expect(c.user.state, isA<UserSessionAuthenticated>());
        expect(c.failure.isRecoveryScheduled, isFalse);
      });
    });
  });

  group('what happens while it is being asked for', () {
    /// A recovery whose configuration is on its way.
    void whileAsking(String what, void Function(_Console c) body) {
      test(what, () {
        onClock((c) {
          c.signInWithWorkingAssistance();
          c.ice.isHolding = true;
          c.losePeer();
          expect(c.state, isA<WebRtcConfiguring>());
          expect(c.ice.inFlight, 1);
          body(c);
        });
      });
    }

    whileAsking('FINALIZAR', (c) {
      c.session.add(const RemoteSessionCloseRequested());
      c.run();
      expect(c.ice.cancelledCount, 1);
      c
        ..ice.release()
        ..run();
      expect(c.rest.closedIds, [remoteSessionId]);
      expect(c.peers.sessions, hasLength(1));
      c.expectOver();
    });

    whileAsking('the tablet or the backend closes the session', (c) {
      c.rest.current = null;
      c.realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'DEVICE');
      c.run();
      c
        ..ice.release()
        ..run();
      expect(c.peers.sessions, hasLength(1));
      c.expectOver();
    });

    whileAsking('the technician signs out', (c) {
      c.user.add(const UserSessionSignOutRequested());
      c.run();
      c
        ..ice.release()
        ..run();
      expect(c.user.state, isA<UserSessionUnauthenticated>());
      expect(c.peers.sessions, hasLength(1));
      c.expectOver();
    });

    whileAsking('the technician is revoked', (c) {
      c.auth.checkStatusError = unauthorized;
      c.rest.currentFailure = const AuthFailure();
      c.realtime.emitServerDisconnected();
      c.run();
      c
        ..ice.release()
        ..run();
      expect(c.user.state, isA<UserSessionUnauthenticated>());
      expect(c.peers.sessions, hasLength(1));
      c.expectOver();
    });

    whileAsking('the socket drops and comes back: the old request is given '
        'up, and there is one peer', (c) {
      c.realtime.emitReconnecting();
      c.run();
      expect(c.ice.cancelledCount, 1);
      expect(c.state, isA<WebRtcIdle>());
      c.ice.isHolding = false;
      c.realtime.emitConnected();
      c.run();
      expect(c.ice.requests, hasLength(3));
      expect(c.peers.configurations.last, turnConfiguration(3));
      expect(c.offers, 2);
      expect(c.openPeers, 1);
    });

    whileAsking('the tablet enters the room again: the offer on its way '
        'reaches it, nothing is doubled', (c) {
      c.realtime.emitPeerJoined(remoteSessionId);
      c.run();
      c
        ..ice.release()
        ..run();
      expect(c.ice.requests, hasLength(2));
      expect(c.offers, 2);
      expect(c.openPeers, 1);
    });

    whileAsking('remote control stays where its own rules put it', (c) {
      expect(c.state.remoteControl.isSessionActive, isTrue);
      expect(c.state.canSendRemoteNavigation, isFalse);
      c
        ..ice.release()
        ..run();
      // Servers are not a channel, and not an authority.
      expect(c.state.canSendRemoteNavigation, isFalse);
      c
        ..relayAndAnswer()
        ..establish();
      expect(c.state.canSendRemoteNavigation, isTrue);
    });
  });

  test('a configuration that came authorizes nothing by itself: with the '
      'session unconfirmed, no control', () {
    onClock((c) {
      c.signInWithWorkingAssistance();
      c.rest.currentFailure = const NetworkFailure();
      c.session.add(const RemoteSessionRefreshRequested());
      c.run();
      expect(c.state.isConnected, isTrue);
      expect(c.state.canSendRemoteNavigation, isFalse);
    });
  });
}
