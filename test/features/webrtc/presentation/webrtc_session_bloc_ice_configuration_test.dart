import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/ice_configuration_answer.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_ice_configuration.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_transport_sample.dart';
import 'package:remote_control_web/features/webrtc/domain/services/ice_configuration_source.dart';
import 'package:remote_control_web/features/webrtc/domain/services/webrtc_negotiation_watchdog.dart';
import 'package:remote_control_web/features/webrtc/presentation/bloc/webrtc_session/webrtc_session_bloc.dart';

import '../../../support/ice_configuration_test_doubles.dart';
import '../../../support/webrtc_test_doubles.dart';

const _session = '3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10';
const _otherSession = '9a0f3d1b-4c88-9e64-6f2a-5c7e8b103d1b';
const _configurationTimeout = WebRtcSessionBloc.defaultConfigurationTimeout;
const _establishment = WebRtcSessionBloc.defaultEstablishmentTimeout;
const _instant = Duration(milliseconds: 1);

/// The negotiation around the request of its ICE configuration, with the
/// production times on a clock the test moves.
class _Harness {
  _Harness(this.time) {
    bloc = WebRtcSessionBloc(
      peerClient: peers,
      signalingClient: signaling,
      iceConfigurations: ice,
      clock: () => time.elapsed,
    );
    bloc.stream.listen(states.add);
  }

  final FakeAsync time;
  final peers = FakeWebRtcPeerClient();
  final signaling = FakeTechnicianSignalingClient()
    ..joinedRemoteSessionId = _session;
  final ice = FakeIceConfigurationSource();
  late final WebRtcSessionBloc bloc;
  final List<WebRtcSessionState> states = [];

  WebRtcSessionState get state => bloc.state;
  FakeWebRtcPeerSession get peer => peers.last;
  int get offers => signaling.sentOffers.length;

  void run() {
    for (var i = 0; i < 12; i++) {
      time.elapse(Duration.zero);
    }
  }

  void wait(Duration duration) {
    time.elapse(duration);
    run();
  }

  void add(WebRtcSessionEvent event) {
    bloc.add(event);
    run();
  }

  void negotiate({String id = _session, bool isRecovery = false}) =>
      add(WebRtcNegotiationRequested(id, isRecovery: isRecovery));

  void answerIce(IceConfigurationOutcome outcome, {int? index}) {
    ice.answer(outcome, index: index);
    run();
  }

  void expectNothingCreated() {
    expect(peers.sessions, isEmpty);
    expect(offers, 0);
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

  void onClock(void Function(_Harness h) body) => fakeAsync((time) {
    final h = _Harness(time);
    body(h);
    if (!h.bloc.isClosed) h.bloc.add(const WebRtcSessionTerminated());
    h.run();
    unawaited(h.bloc.close());
    unawaited(h.signaling.dispose());
    h.run();
    expect(time.pendingTimers, isEmpty, reason: 'a timer was left');
  });

  IceConfigurationReady ready([int n = 1]) =>
      IceConfigurationReady(turnConfiguration(n));

  group('before the offer', () {
    test('there is no peer connection until the configuration is there, and '
        'it is built with it', () {
      onClock((h) {
        h
          ..ice.isHolding = true
          ..negotiate();

        expect(h.state, const WebRtcConfiguring(remoteSessionId: _session));
        expect(h.ice.asked, [_session]);
        h.wait(const Duration(seconds: 5));
        h.expectNothingCreated();

        h.answerIce(ready());
        expect(h.peers.configurations.single, turnConfiguration(1));
        // Nothing else of the negotiation changed.
        expect(h.peer.calls, ['channel', 'video', 'offer']);
        expect(h.offers, 1);
        expect(h.state, isA<WebRtcConnecting>());
        expect(h.states.map((state) => state.runtimeType), [
          WebRtcConfiguring,
          WebRtcPreparing,
          WebRtcOffering,
          WebRtcConnecting,
        ]);
      });
    });

    test('a legitimately empty configuration makes a peer connection with an '
        'empty list', () {
      onClock((h) {
        h.negotiate();
        expect(h.peers.configurations.single, const WebRtcIceConfiguration());
        expect(h.offers, 1);
      });
    });

    test(
      'readiness repeated while it is being asked for asks nothing more',
      () {
        onClock((h) {
          h
            ..ice.isHolding = true
            ..negotiate()
            ..negotiate()
            ..negotiate(isRecovery: true);
          expect(h.ice.asked, hasLength(1));
          h.answerIce(ready());
          expect(h.peers.sessions, hasLength(1));
          expect(h.offers, 1);
        });
      },
    );

    test('what arrives from signaling meanwhile touches nothing', () {
      onClock((h) {
        h
          ..ice.isHolding = true
          ..negotiate();
        h.signaling
          ..emitAnswer(_session)
          ..emitIceCandidate(_session, 'candidate:1');
        h.run();
        expect(h.state, isA<WebRtcConfiguring>());
        h.answerIce(ready());
        // Neither belongs to the offer that goes out now.
        expect(h.peer.appliedAnswers, isEmpty);
        expect(h.peer.addedIceCandidates, isEmpty);
      });
    });
  });

  group('no configuration', () {
    test('not obtained: a failure the recovery can do something about, and '
        'never a peer connection with less', () {
      onClock((h) {
        h
          ..ice.outcome = const IceConfigurationNotObtained()
          ..negotiate();
        final failed = h.state as WebRtcFailed;
        expect(failed.reason, WebRtcFailureReason.iceConfigurationUnavailable);
        expect(failed.iceRefusal, isNull);
        expect(failed.lacksIceConfiguration, isTrue);
        expect(failed.hasStalled, isFalse);
        expect(failed.canRetryConnection, isTrue);
        expect(h.bloc.isWatched, isFalse);
        h
          ..expectNothingCreated()
          ..wait(const Duration(minutes: 10));
        // Nothing on its own: the schedule is the console's.
        expect(h.ice.asked, hasLength(1));
      });
    });

    for (final refusal in IceConfigurationRefusal.values) {
      test('${refusal.name}: said as it is, and nothing is created', () {
        onClock((h) {
          h
            ..ice.outcome = IceConfigurationDenied(refusal)
            ..negotiate();
          final failed = h.state as WebRtcFailed;
          expect(failed.reason, WebRtcFailureReason.iceConfigurationRefused);
          expect(failed.iceRefusal, refusal);
          h.expectNothingCreated();
        });
      });
    }

    test('the next negotiation asks again, and gets its own', () {
      onClock((h) {
        h
          ..ice.outcome = const IceConfigurationNotObtained()
          ..negotiate()
          ..ice.outcome = ready(2)
          ..negotiate(isRecovery: true);
        expect(h.ice.asked, hasLength(2));
        expect(h.peers.configurations, [turnConfiguration(2)]);
        expect(h.state, isA<WebRtcConnecting>());
      });
    });
  });

  group('the watchdog', () {
    test('a request that never ends does not hold the negotiation', () {
      onClock((h) {
        h
          ..ice.isHolding = true
          ..negotiate()
          ..wait(_configurationTimeout - _instant);
        expect(h.state, isA<WebRtcConfiguring>());

        h.wait(_instant);
        final failed = h.state as WebRtcFailed;
        expect(failed.reason, WebRtcFailureReason.iceConfigurationUnavailable);
        expect(failed.timeout!.phase, WebRtcNegotiationPhase.configuration);
        expect(failed.timeout!.stall, WebRtcStall.configurationPending);
        // There was no connection that could have stalled.
        expect(failed.hasStalled, isFalse);
        expect(h.ice.abandonCount, greaterThan(0));

        // The answer comes after all. It creates nothing.
        h.answerIce(ready());
        h.expectNothingCreated();
        expect(h.state, same(failed));
      });
    });

    test('the time of the request is not taken from the connection', () {
      onClock((h) {
        h
          ..ice.isHolding = true
          ..negotiate()
          ..wait(_configurationTimeout - _instant)
          ..answerIce(ready());
        h.signaling.emitAnswer(_session);
        h
          ..run()
          ..wait(_establishment - _instant);
        expect(h.state, isA<WebRtcConnecting>());
        h.wait(_instant);
        final failed = h.state as WebRtcFailed;
        expect(failed.reason, WebRtcFailureReason.establishmentTimedOut);
        expect(failed.timeout!.elapsed, greaterThan(_establishment));
      });
    });

    test('the offer has all its time too', () {
      onClock((h) {
        final gate = Completer<void>();
        h.signaling.offerGate = gate.future;
        h
          ..ice.isHolding = true
          ..negotiate()
          ..wait(const Duration(seconds: 9))
          ..answerIce(ready())
          ..wait(_establishment - _instant);
        expect(h.state, isA<WebRtcOffering>());
        h.wait(_instant);
        expect(
          (h.state as WebRtcFailed).timeout!.stall,
          WebRtcStall.offerNotRelayed,
        );
        gate.complete();
      });
    });

    test('a relay that refuses the credentials leaves ICE new: still out of '
        'time, still retried with new ones', () {
      onClock((h) {
        h
          ..ice.outcome = ready()
          ..negotiate();
        h.signaling.emitAnswer(_session);
        h
          ..run()
          ..wait(_establishment);
        final failed = h.state as WebRtcFailed;
        expect(failed.timeout!.stall, WebRtcStall.noLocalCandidates);
        h
          ..ice.outcome = ready(2)
          ..negotiate(isRecovery: true);
        expect(h.peers.configurations.last, turnConfiguration(2));
        expect(h.peers.sessions.first.isClosed, isTrue);
      });
    });
  });

  group('an answer nobody waits for any more creates nothing', () {
    /// Holds the configuration, does [meanwhile], and lets it arrive.
    void late(
      String what,
      void Function(_Harness h) meanwhile, {
      Type ends = WebRtcIdle,
    }) {
      test(what, () {
        onClock((h) {
          h
            ..ice.isHolding = true
            ..negotiate();
          meanwhile(h);
          h
            ..run()
            ..answerIce(ready(), index: 0)
            ..wait(const Duration(minutes: 1));
          h.expectNothingCreated();
          expect(h.state.runtimeType, ends);
          expect(h.bloc.isWatched, isFalse);
        });
      });
    }

    // FINALIZAR, remote-session:closed, a read without the session, a sign out
    // and a revocation are all this event for the BLoC.
    late('the session ended', (h) => h.add(const WebRtcSessionTerminated()));

    late('the room was lost', (h) => h.add(const WebRtcSignalingLost()));

    late('both, one after the other', (h) {
      h
        ..add(const WebRtcSignalingLost())
        ..add(const WebRtcSessionTerminated());
    });

    test('the BLoC was closed', () {
      fakeAsync((time) {
        final h = _Harness(time)
          ..ice.isHolding = true
          ..negotiate();
        unawaited(h.bloc.close());
        h
          ..run()
          ..answerIce(ready());
        h.expectNothingCreated();
        expect(h.ice.forgetCount, 1);
        expect(time.pendingTimers, isEmpty);
        unawaited(h.signaling.dispose());
      });
    });

    test('another session took its place: each one gets its own', () {
      onClock((h) {
        h
          ..ice.isHolding = true
          ..negotiate()
          ..negotiate(id: _otherSession);
        expect(h.ice.asked, [_session, _otherSession]);

        h.answerIce(ready(1), index: 0);
        h.expectNothingCreated();
        expect(h.state, isA<WebRtcConfiguring>());
        expect(h.state.remoteSessionId, _otherSession);

        h.answerIce(ready(2), index: 1);
        expect(h.peers.configurations, [turnConfiguration(2)]);
        expect(h.peer.remoteSessionId, _otherSession);
        expect(h.offers, 1);
      });
    });

    test('the socket came back before the answer: one peer, with the second '
        'one', () {
      onClock((h) {
        h
          ..ice.isHolding = true
          ..negotiate()
          ..add(const WebRtcSignalingLost())
          ..negotiate();
        h
          ..answerIce(ready(2), index: 1)
          ..answerIce(ready(1), index: 0);
        expect(h.peers.configurations, [turnConfiguration(2)]);
        expect(h.offers, 1);
        expect(h.peers.sessions, hasLength(1));
      });
    });
  });

  group('credentials', () {
    test('are let go with the session, and only with it', () {
      onClock((h) {
        h
          ..ice.outcome = ready()
          ..negotiate();
        h.peer.emitPeerState(WebRtcPeerConnectionState.failed);
        h
          ..run()
          ..add(const WebRtcSignalingLost())
          ..negotiate(isRecovery: true);
        expect(h.ice.forgetCount, 0);

        h.add(const WebRtcSessionTerminated());
        expect(h.ice.forgetCount, 1);
      });
    });

    test('never reach a state, the log or signaling', () {
      onClock((h) {
        h
          ..ice.outcome = ready()
          ..negotiate();
        h.add(const WebRtcSessionTerminated());
        h.negotiate();
        final everything = [
          ...log,
          for (final state in h.states) '$state ${state.props}',
          for (final offer in h.signaling.sentOffers) '$offer ${offer.sdp}',
        ].join('\n');
        expect(everything, isNot(contains('secret')));
        expect(everything, isNot(contains(turnHost)));
      });
    });
  });

  group('readTransport', () {
    const sample = WebRtcTransportSample(
      pairId: 'CP1',
      route: WebRtcTransportRoute.relay,
      takenAt: Duration(seconds: 1),
    );

    void connect(_Harness h) {
      h.negotiate();
      h.signaling.emitAnswer(_session);
      h.peer
        ..transportSample = sample
        ..emitPeerState(WebRtcPeerConnectionState.connected);
      h.run();
    }

    WebRtcTransportSample? read(_Harness h, [String id = _session]) {
      WebRtcTransportSample? read;
      unawaited(h.bloc.readTransport(id).then((value) => read = value));
      h.run();
      return read;
    }

    test('only of the connection that works, of that session', () {
      onClock((h) {
        expect(read(h), isNull);
        h.negotiate();
        expect(read(h), isNull);
        h.add(const WebRtcSessionTerminated());

        connect(h);
        expect(read(h), sample);
        expect(read(h, _otherSession), isNull);

        h.peer.emitPeerState(WebRtcPeerConnectionState.disconnected);
        h.run();
        expect(read(h), isNull);
      });
    });

    test('not of one that was replaced while the browser answered', () {
      onClock((h) {
        connect(h);
        final gate = Completer<void>();
        h.peer.sampleTransportGate = gate.future;
        WebRtcTransportSample? reading;
        var isDone = false;
        unawaited(
          h.bloc.readTransport(_session).then((value) {
            reading = value;
            isDone = true;
          }),
        );
        h
          ..run()
          ..add(const WebRtcSessionTerminated());
        gate.complete();
        h.run();
        expect(isDone, isTrue);
        expect(reading, isNull);
      });
    });
  });
}
