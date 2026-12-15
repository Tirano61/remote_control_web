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
import 'package:remote_control_web/features/remote_control/domain/entities/normalized_remote_point.dart';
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
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_ice_configuration.dart';
import 'package:remote_control_web/features/webrtc/domain/services/webrtc_negotiation_watchdog.dart';
import 'package:remote_control_web/features/webrtc/presentation/bloc/webrtc_session/webrtc_session_bloc.dart';

import '../../support/auth_test_doubles.dart';
import '../../support/console_test_doubles.dart';
import '../../support/realtime_test_doubles.dart';
import '../../support/remote_session_test_doubles.dart';
import '../../support/webrtc_test_doubles.dart';

const _timeout = WebRtcSessionBloc.defaultEstablishmentTimeout;
const _delays = TechnicianConsoleCoordinator.defaultWebRtcRecoveryDelays;
const _attempts =
    TechnicianConsoleCoordinator.maxAutomaticWebRtcRecoveriesPerSession;
const _instant = Duration(milliseconds: 1);

/// The whole console with the production times, on a clock the test moves.
///
/// Everything is real but the transports, as in
/// `technician_console_session_recovery_test.dart`.
class _Console {
  _Console(this.time) {
    final authRepository = AuthRepositoryImpl(
      remoteDataSource: auth,
      tokenStorage: InMemoryUserTokenStorage()..token = 'stored-user-jwt',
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
    webRtc = WebRtcSessionBloc(
      peerClient: peers,
      signalingClient: signaling,
      iceConfiguration: const WebRtcIceConfiguration(),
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
  final rest = FakeRemoteSessionRepository();
  final realtime = FakeTechnicianRealtimeClient()..peerJoinedOnJoin = true;
  final peers = FakeWebRtcPeerClient();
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

  int get failures => states.whereType<WebRtcFailed>().toSet().length;

  WebRtcSessionState get state => webRtc.state;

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

  /// The backend relayed the offer and the tablet, which still holds its
  /// capture, answered it.
  void relayAndAnswer() {
    realtime.answerRelayAck({
      'delivered': true,
      'remoteSessionId': remoteSessionId,
    });
    run();
    answer();
  }

  void answer() {
    realtime.emitSignalingEvent('webrtc:answer', {
      'remoteSessionId': remoteSessionId,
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
    webRtc.add(
      const WebRtcRemotePictureChanged(
        remoteSessionId: remoteSessionId,
        isDisplayed: true,
      ),
    );
    run();
  }

  void signInWithWorkingAssistance() {
    signIn();
    relayAndAnswer();
    establish();
    expect(state.canSendRemoteControl, isTrue);
  }

  /// What WEB Prompt 35 saw (T4): the connection is lost, the recovery's offer
  /// is answered, and ICE never leaves `new`.
  void loseItAndStall() {
    peers.last.emitPeerState(WebRtcPeerConnectionState.failed);
    run();
    relayAndAnswer();
    expect(state, isA<WebRtcConnecting>());
  }

  void tap() {
    webRtc.add(
      const WebRtcRemoteTapRequested(
        remoteSessionId: remoteSessionId,
        point: NormalizedRemotePoint(0.5, 0.5),
      ),
    );
    run();
  }

  /// Nothing about the session was touched by whatever went wrong locally.
  void expectSessionUntouched({int activations = 0}) {
    expect(rest.closedIds, isEmpty);
    expect(rest.createdSupportRequestIds, isEmpty);
    expect(rest.activatedIds, hasLength(activations));
    expect(session.state.session?.id, remoteSessionId);
    expect(session.state.hasLiveSession, isTrue);
    expect(user.state, isA<UserSessionAuthenticated>());
  }

  /// Nothing is offered, read or kept alive from here on.
  void expectOver() {
    final offersBefore = offers;
    final readsBefore = rest.currentCount;
    expect(webRtc.isWatched, isFalse);
    expect(openPeers, 0);
    wait(const Duration(minutes: 10));
    expect(offers, offersBefore);
    expect(rest.currentCount, readsBefore);
    expect(openPeers, 0);
    expect(state, isA<WebRtcIdle>());
  }

  void dispose() {
    coordinator.dispose();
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
    signaling.dispose();
    realtime.dispose();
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

  void onClock(void Function(_Console c) body) {
    fakeAsync((time) {
      final console = _Console(time);
      body(console);
      console.dispose();
      // Nothing is left but the signaling client's wait for the ACK of an
      // offer the test never acknowledged, which touches nobody.
      expect(
        time.pendingTimers.where(
          (timer) =>
              timer.duration != TechnicianSignalingClientImpl.defaultAckTimeout,
        ),
        isEmpty,
      );
    });
  }

  group('reproduction (T10A, WEB Prompt 35 T4)', () {
    test('a recovery whose ICE stays new for ever is released and retried, '
        'once, on the same session', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.loseItAndStall();
        final stalled = c.peers.last;
        final reads = c.rest.currentCount;
        c.wait(_timeout - _instant);
        // Before Prompt 36 it stayed here for good: 87 s seen, no end in sight.
        expect(c.state, isA<WebRtcConnecting>());
        expect(stalled.isClosed, isFalse);

        c.wait(_instant);
        // Released at once; the second attempt of the run waits its turn.
        expect(stalled.closeCount, 1);
        expect(stalled.hasListener, isFalse);
        expect(c.openPeers, 0);
        final failed = c.state as WebRtcFailed;
        expect(failed.reason, WebRtcFailureReason.establishmentTimedOut);
        expect(failed.timeout!.stall, WebRtcStall.noLocalCandidates);
        expect(failed.isRecoveryScheduled, isTrue);
        expect(c.offers, 2);
        expect(c.rest.currentCount, reads);

        c.wait(_delays[1]);
        // REST first, then exactly one offer.
        expect(c.rest.currentCount, reads + 1);
        expect(c.offers, 3);
        expect(c.openPeers, 1);
        expect(c.peers.last.remoteSessionId, remoteSessionId);
        c.expectSessionUntouched();
      });
    });
  });

  group('recovery', () {
    test('25. connectivity back during the retries: control returns, and '
        'the schedule with it', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.loseItAndStall();
        c.wait(_timeout);
        c.wait(_delays[1]);
        c.relayAndAnswer();
        expect(c.state.hasStalled, isTrue);
        c.establish();

        expect(c.state.canSendRemoteControl, isTrue);
        expect(c.state.hasStalled, isFalse);
        c.tap();
        expect(c.peers.last.sentRemoteControlCommands, hasLength(1));
        c.expectSessionUntouched();

        // A later loss has the whole schedule again: its first attempt is now.
        final offers = c.offers;
        c.peers.last.emitPeerState(WebRtcPeerConnectionState.failed);
        c.run();
        expect(c.offers, offers + 1);
      });
    });

    test('26, 27. a path that never exists (TURN unreachable for good): a '
        'bounded, spaced run, then REINTENTAR', () {
      onClock((c) {
        c.signIn();
        final offeredAt = <Duration>[c.time.elapsed];
        final start = c.time.elapsed;
        final reads = c.rest.currentCount;
        while (c.time.elapsed - start < const Duration(minutes: 5)) {
          final before = c.offers;
          if (c.state is WebRtcOffering) c.relayAndAnswer();
          c.wait(const Duration(seconds: 1));
          if (c.offers > before) offeredAt.add(c.time.elapsed);
          expect(c.openPeers, lessThanOrEqualTo(1));
        }

        // 20 s each, and the schedule's waits in between.
        expect(offeredAt.map((at) => (at - start).inSeconds), [
          0,
          20,
          45,
          80,
          130,
        ]);
        expect(c.offers, _attempts + 1);
        expect(c.rest.currentCount, reads + _attempts);

        final failed = c.state as WebRtcFailed;
        expect(failed.isRecoveryScheduled, isFalse);
        expect(failed.canRetryConnection, isTrue);
        expect(failed.timeout!.attempt, _attempts + 1);
        c.expectSessionUntouched();

        // Still recoverable: the technician asks, and it works this time.
        c.webRtc.add(const WebRtcConnectionRetryRequested(remoteSessionId));
        c.run();
        expect(c.offers, _attempts + 2);
        c.relayAndAnswer();
        c.establish();
        expect(c.state.canSendRemoteControl, isTrue);
      });
    });

    test('33. REST failing spends the attempt and the next one reads again; '
        'no offer goes out unconfirmed', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.loseItAndStall();
        c.rest.currentFailure = const NetworkFailure();
        c.wait(_timeout);
        c.wait(_delays[1]);
        expect(c.offers, 2);
        expect(c.state, isA<WebRtcFailed>());
        expect(c.state.isRecoveryScheduled, isTrue);

        c.rest.currentFailure = null;
        c.wait(_delays[2]);
        expect(c.offers, 3);
        expect(c.openPeers, 1);
      });
    });

    test('10. failed and the timeout together: one attempt, one offer', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.loseItAndStall();
        final stalled = c.peers.last;
        c.time.elapse(_timeout);
        stalled.emitPeerState(WebRtcPeerConnectionState.failed);
        c.run();
        c.wait(_delays[1]);
        expect(c.offers, 3);
        expect(stalled.closeCount, 1);
        expect(c.openPeers, 1);
      });
    });

    test('a first connection that stalls is retried, and the session is '
        'activated once', () {
      onClock((c) {
        c.signIn(status: RemoteSessionStatus.connecting);
        c.relayAndAnswer();
        c.wait(_timeout);
        c.run();
        // The first attempt of the schedule is immediate.
        expect(c.offers, 2);
        expect(c.rest.activatedIds, isEmpty);
        c.relayAndAnswer();
        c.establish();
        c.expectSessionUntouched(activations: 1);
        expect(c.state.canSendRemoteControl, isTrue);
      });
    });

    test('30, 32. several attempts leave one listener, one peer and one '
        'timer', () {
      onClock((c) {
        c.signIn();
        for (var i = 0; i < 3; i++) {
          c.relayAndAnswer();
          c.wait(_timeout);
          c.wait(_delays[i]);
        }
        c.relayAndAnswer();
        expect(c.peers.sessions, hasLength(4));
        expect(c.peers.sessions.where((peer) => peer.hasListener), [
          same(c.peers.last),
        ]);
        for (final peer in c.peers.sessions) {
          expect(peer.appliedAnswers, hasLength(1));
          expect(peer.closeCount, identical(peer, c.peers.last) ? 0 : 1);
        }
        // The watchdog's and the socket's "stable" one, nothing else.
        expect(
          c.time.pendingTimers.map((timer) => timer.duration).toSet(),
          containsAll([_timeout]),
        );
        expect(
          c.time.pendingTimers.where((timer) => timer.duration == _timeout),
          hasLength(1),
        );
      });
    });
  });

  group('signaling', () {
    test('19, 20. the socket lost while connecting: released, and one offer '
        'when it is back', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.loseItAndStall();
        c.wait(const Duration(seconds: 10));
        c.realtime.emitReconnecting();
        c.run();
        expect(c.openPeers, 0);
        expect(c.webRtc.isWatched, isFalse);
        // Past the moment the old one would have ended.
        c.wait(const Duration(seconds: 30));
        expect(c.offers, 2);

        c.realtime.emitConnected();
        c.run();
        expect(c.offers, 3);
        c.wait(const Duration(seconds: 1));
        expect(c.offers, 3);
        expect(c.openPeers, 1);
      });
    });

    test('J. the socket back while an attempt waits: one negotiation, not '
        'two', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.loseItAndStall();
        c.wait(_timeout);
        expect(c.state.isRecoveryScheduled, isTrue);

        c.realtime.emitReconnecting();
        c.run();
        c.realtime.emitConnected();
        c.run();
        c.relayAndAnswer();
        c.wait(_delays[1]);
        expect(c.offers, 3);
        expect(c.openPeers, 1);
        c.establish();
        expect(c.state.canSendRemoteControl, isTrue);
      });
    });

    test('21. the tablet rejoining while ICE is stuck changes nothing; while '
        'an attempt waits it brings it forward, once', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.loseItAndStall();
        c.realtime.emitPeerJoined(remoteSessionId);
        c.run();
        expect(c.offers, 2);

        c.wait(_timeout);
        expect(c.offers, 2);
        c.realtime
          ..emitPeerJoined(remoteSessionId)
          ..emitPeerJoined(remoteSessionId);
        c.run();
        expect(c.offers, 3);
        c.relayAndAnswer();
        c.wait(_delays[1]);
        expect(c.offers, 3);
        expect(c.openPeers, 1);
      });
    });

    test('34. an answer to the released negotiation is not applied to the '
        'next one', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.loseItAndStall();
        c.wait(_timeout);
        // Nothing to apply it to.
        c.answer();
        expect(c.state, isA<WebRtcFailed>());
        c.wait(_delays[1]);
        // The new offer has not been relayed: it cannot be its answer.
        c.answer();
        expect(c.peers.last.appliedAnswers, isEmpty);
        c.relayAndAnswer();
        expect(c.peers.last.appliedAnswers, hasLength(1));
      });
    });

    test('I. an answer later than its deadline still gets the whole time to '
        'connect', () {
      onClock((c) {
        c.signIn();
        c.realtime.answerRelayAck({
          'delivered': true,
          'remoteSessionId': remoteSessionId,
        });
        c.run();
        // REST is out of reach, so nothing replaces the unanswered offer.
        c.rest.currentFailure = const NetworkFailure();
        c.wait(const Duration(minutes: 3));
        expect(c.state.isAnswerOverdue, isTrue);
        expect(c.offers, 1);
        c.rest.currentFailure = null;
        c.answer();
        expect(c.state.isAnswerOverdue, isFalse);
        c.wait(_timeout - _instant);
        expect(c.state, isA<WebRtcConnecting>());
        c.establish();
        expect(c.state.isConnected, isTrue);
        expect(c.offers, 1);
      });
    });

    test('35. a Wi-Fi cut: the lost offer, the tablet back, and a stall on '
        'the way are one recovery', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.peers.last.emitPeerState(WebRtcPeerConnectionState.failed);
        c.run();
        c.realtime.answerRelayAck({
          'delivered': true,
          'remoteSessionId': remoteSessionId,
        });
        c.run();
        c.wait(const Duration(seconds: 2));
        c.realtime.emitPeerJoined(remoteSessionId);
        c.run();
        expect(c.offers, 3);
        c.relayAndAnswer();
        c.wait(_timeout);
        c.wait(_delays[1]);
        expect(c.offers, 4);
        c.relayAndAnswer();
        c.establish();
        expect(c.state.canSendRemoteControl, isTrue);
        expect(c.openPeers, 1);
        c.expectSessionUntouched();
      });
    });
  });

  group('authority', () {
    /// Stuck with the watchdog running, and timed out with an attempt planned.
    void atBothMoments(String name, void Function(_Console c) body) {
      test('$name, while it is stuck', () {
        onClock((c) {
          c.signInWithWorkingAssistance();
          c.loseItAndStall();
          c.wait(const Duration(seconds: 10));
          body(c);
        });
      });
      test('$name, while an attempt waits', () {
        onClock((c) {
          c.signInWithWorkingAssistance();
          c.loseItAndStall();
          c.wait(_timeout);
          expect(c.state.isRecoveryScheduled, isTrue);
          body(c);
        });
      });
    }

    atBothMoments('17. FINALIZAR', (c) {
      c.session.add(const RemoteSessionCloseRequested());
      c.run();
      expect(c.rest.closedIds, [remoteSessionId]);
      expect(c.session.state.hasLiveSession, isFalse);
      c.expectOver();
    });

    atBothMoments('18. the session CLOSED by the backend', (c) {
      c.rest.current = null;
      c.realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
      c.run();
      expect(c.rest.closedIds, isEmpty);
      expect(c.session.state.hasLiveSession, isFalse);
      c.expectOver();
    });

    atBothMoments('15. signing out', (c) {
      c.user.add(const UserSessionSignOutRequested());
      c.run();
      expect(c.user.state, isA<UserSessionUnauthenticated>());
      c.expectOver();
    });

    atBothMoments('16. the technician revoked', (c) {
      c.auth.checkStatusError = unauthorized;
      c.rest
        ..current = null
        ..currentFailure = const AuthFailure();
      c.realtime.emitServerDisconnected();
      c.run();
      expect(c.user.state, isA<UserSessionUnauthenticated>());
      c.expectOver();
    });

    test('a session closed without a word is found by the attempt\'s own '
        'read: no offer', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.loseItAndStall();
        c.rest.current = null;
        c.wait(_timeout);
        c.wait(_delays[1]);
        expect(c.session.state.hasLiveSession, isFalse);
        expect(c.offers, 2);
        c.expectOver();
      });
    });

    test('31. no command leaves while it is stuck, nor with the peers back '
        'and the authority gone', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.loseItAndStall();
        c.tap();
        c.wait(_timeout);
        c.tap();
        c.wait(_delays[1]);
        c.relayAndAnswer();
        // The socket goes the instant the peers connect.
        c.peers.last
          ..emitPeerState(WebRtcPeerConnectionState.connected)
          ..emitControlChannelState(WebRtcDataChannelState.open)
          ..emitRemoteVideoTrack();
        c.run();
        c.realtime.emitReconnecting();
        c.run();
        expect(c.state.isConnected, isTrue);
        expect(c.state.remoteControl.isSessionActive, isFalse);
        c.tap();
        for (final peer in c.peers.sessions) {
          expect(peer.sentRemoteControlCommands, isEmpty);
        }
      });
    });

    test('the log tells a timeout from a close', () {
      onClock((c) {
        c.signInWithWorkingAssistance();
        c.loseItAndStall();
        c.wait(_timeout);
        c.wait(_delays[1]);
        c.relayAndAnswer();
        c.rest.current = null;
        c.realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
        c.run();
        expect(
          log.where((line) => line.contains('negotiation timed out')),
          hasLength(1),
        );
        expect(
          log.where((line) => line.contains('(establishmentTimedOut)')),
          hasLength(1),
        );
        expect(
          log.where((line) => line.contains('ended with its session')),
          hasLength(1),
        );
      });
    });
  });
}
