import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/signaling/data/technician_signaling_client_impl.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_ice_configuration.dart';
import 'package:remote_control_web/features/webrtc/domain/services/webrtc_negotiation_watchdog.dart';
import 'package:remote_control_web/features/webrtc/presentation/bloc/webrtc_session/webrtc_session_bloc.dart';

import '../../../support/webrtc_test_doubles.dart';

const _sessionId = '3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10';
const _otherSessionId = '9a0f3d1b-4c88-9e64-6f2a-5c7e8b103d1b';
const _timeout = WebRtcSessionBloc.defaultEstablishmentTimeout;
const _answerDeadline = WebRtcSessionBloc.defaultAnswerDeadline;
const _instant = Duration(milliseconds: 1);

/// A BLoC with the production times, on a clock the test moves.
class _Harness {
  _Harness(this.time)
    : peers = FakeWebRtcPeerClient(),
      signaling = FakeTechnicianSignalingClient()
        ..joinedRemoteSessionId = _sessionId {
    bloc = WebRtcSessionBloc(
      peerClient: peers,
      signalingClient: signaling,
      iceConfiguration: const WebRtcIceConfiguration(),
      clock: () => time.elapsed,
    );
    subscription = bloc.stream.listen(states.add);
  }

  final FakeAsync time;
  final FakeWebRtcPeerClient peers;
  final FakeTechnicianSignalingClient signaling;
  late final WebRtcSessionBloc bloc;
  late final StreamSubscription<WebRtcSessionState> subscription;
  final List<WebRtcSessionState> states = [];

  WebRtcSessionState get state => bloc.state;
  FakeWebRtcPeerSession get peer => peers.last;

  int get failures => states.whereType<WebRtcFailed>().length;

  void run() {
    for (var i = 0; i < 12; i++) {
      time.elapse(Duration.zero);
    }
  }

  void wait(Duration duration) {
    time.elapse(duration);
    run();
  }

  void negotiate({String id = _sessionId, bool recovery = false}) {
    bloc.add(WebRtcNegotiationRequested(id, isRecovery: recovery));
    run();
  }

  void answer() {
    signaling.emitAnswer(_sessionId);
    run();
  }

  void peerState(WebRtcPeerConnectionState state, [FakeWebRtcPeerSession? on]) {
    (on ?? peer).emitPeerState(state);
    run();
  }

  void iceState(WebRtcIceConnectionState state) {
    peer.emitIceState(state);
    run();
  }

  void channel(WebRtcDataChannelState state) {
    peer.emitControlChannelState(state);
    run();
  }

  /// Offer relayed and answered; ICE has not said a word.
  void negotiateAndAnswer({bool recovery = false}) {
    negotiate(recovery: recovery);
    answer();
  }

  void establish() {
    peerState(WebRtcPeerConnectionState.connected);
    channel(WebRtcDataChannelState.open);
  }

  void expectTimedOut(WebRtcStall stall) {
    final failed = state;
    expect(failed, isA<WebRtcFailed>());
    failed as WebRtcFailed;
    expect(failed.reason, WebRtcFailureReason.establishmentTimedOut);
    expect(failed.timeout!.stall, stall);
    expect(failed.hasStalled, isTrue);
    expect(failed.canRetryConnection, isTrue);
    expect(bloc.isWatched, isFalse);
  }

  /// The session ends first: under fake_async the clean-up `close()` awaits
  /// never completes, so what it releases afterwards could not be looked at.
  void dispose() {
    if (!bloc.isClosed) bloc.add(const WebRtcSessionTerminated());
    run();
    subscription.cancel();
    bloc.close();
    signaling.dispose();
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

  void onClock(void Function(_Harness h) body) {
    fakeAsync((time) {
      final harness = _Harness(time);
      body(harness);
      harness.dispose();
      // 28, 32: whatever the test did, no timer outlives the BLoC.
      expect(time.pendingTimers, isEmpty);
    });
  }

  group('a negotiation that gets nowhere', () {
    test('2. ICE new for ever: out of time exactly when it should be', () {
      onClock((h) {
        h.negotiateAndAnswer();
        h.peer.emitLocalCandidate('candidate:1');
        h.run();
        h.wait(_timeout - _instant);
        expect(h.state, isA<WebRtcConnecting>());
        expect(h.peer.isClosed, isFalse);

        // 7.
        h.wait(_instant);
        h.expectTimedOut(WebRtcStall.iceNotStarted);
        expect(h.peer.closeCount, 1);
        // Nothing more on its own: the recovery is the console's.
        h.wait(const Duration(minutes: 10));
        expect(h.peers.sessions, hasLength(1));
        expect(h.failures, 1);
      });
    });

    test('3. ICE checking for ever', () {
      onClock((h) {
        h.negotiateAndAnswer();
        h.iceState(WebRtcIceConnectionState.checking);
        h.peerState(WebRtcPeerConnectionState.connecting);
        h.wait(_timeout);
        h.expectTimedOut(WebRtcStall.iceChecking);
      });
    });

    test('4. ICE with a path and the peer still connecting (DTLS)', () {
      onClock((h) {
        h.negotiateAndAnswer();
        h.peerState(WebRtcPeerConnectionState.connecting);
        h.iceState(WebRtcIceConnectionState.connected);
        h.wait(_timeout);
        h.expectTimedOut(WebRtcStall.secureTransport);
      });
    });

    test('5. no local candidate at all, as a relay that refuses the '
        'credentials leaves it', () {
      onClock((h) {
        h.negotiateAndAnswer();
        h.signaling.emitIceCandidate(_sessionId, 'candidate:remote');
        h.run();
        h.wait(_timeout);
        h.expectTimedOut(WebRtcStall.noLocalCandidates);
        final timeout = (h.state as WebRtcFailed).timeout!;
        expect(timeout.localCandidates, 0);
        expect(timeout.remoteCandidates, 1);
        expect(timeout.iceState, WebRtcIceConnectionState.fresh);
        expect(timeout.peerState, WebRtcPeerConnectionState.fresh);
        expect(timeout.elapsed, _timeout);
      });
    });

    test('a peer connection that is never created', () {
      onClock((h) {
        final gate = Completer<void>();
        h.peers.createGate = gate.future;
        h.negotiate();
        expect(h.state, isA<WebRtcPreparing>());
        h.wait(_timeout);
        h.expectTimedOut(WebRtcStall.offerNotRelayed);

        // Created at last, for nobody: closed, and nothing is said about it.
        gate.complete();
        h.run();
        expect(h.peer.isClosed, isTrue);
        expect(h.signaling.sentOffers, isEmpty);
        expect(h.failures, 1);
      });
    });

    test('connected, and the control channel never opens', () {
      onClock((h) {
        h.negotiateAndAnswer();
        h.wait(const Duration(seconds: 19));
        // Getting there gives the channel its own time.
        h.peerState(WebRtcPeerConnectionState.connected);
        h.wait(_timeout - _instant);
        expect(h.state, isA<WebRtcConnected>());
        h.wait(_instant);
        h.expectTimedOut(WebRtcStall.controlChannel);
      });
    });
  });

  group('6. an offer without an answer', () {
    test('is the answer deadline\'s, and nothing is torn down: somebody may '
        'be reading Android\'s dialog', () {
      onClock((h) {
        h.negotiate();
        h.wait(_timeout + _instant);
        expect(h.state, isA<WebRtcConnecting>());
        expect(h.state.isAnswerOverdue, isFalse);
        h.wait(_answerDeadline - _timeout);
        expect(h.state.isAnswerOverdue, isTrue);
        h.wait(const Duration(minutes: 5));
        expect(h.peer.isClosed, isFalse);
        expect(h.failures, 0);
      });
    });

    test('34. a late answer starts the time of the transport, whole', () {
      onClock((h) {
        h.negotiate();
        h.wait(const Duration(minutes: 2));
        expect(h.bloc.isWatched, isFalse);

        h.answer();
        expect(h.bloc.isWatched, isTrue);
        h.wait(_timeout - _instant);
        expect(h.state, isA<WebRtcConnecting>());
        h.wait(_instant);
        h.expectTimedOut(WebRtcStall.noLocalCandidates);
      });
    });

    test('the relay\'s own verdict comes first', () {
      // Its acknowledgement has less time than the negotiation.
      expect(
        TechnicianSignalingClientImpl.defaultAckTimeout,
        lessThan(_timeout),
      );
    });
  });

  group('a negotiation that works', () {
    test('1, 22. connected and control open: nothing is watched any more', () {
      onClock((h) {
        h.negotiateAndAnswer();
        h.iceState(WebRtcIceConnectionState.checking);
        h.peerState(WebRtcPeerConnectionState.connecting);
        expect(h.bloc.isWatched, isTrue);
        h.establish();
        expect(h.bloc.isWatched, isFalse);
        expect(h.time.pendingTimers, isEmpty);

        h.wait(const Duration(hours: 1));
        expect(h.state, isA<WebRtcConnected>());
        expect(h.failures, 0);
      });
    });

    test('8. at the very last moment', () {
      onClock((h) {
        h.negotiateAndAnswer();
        h.wait(_timeout - _instant);
        h.establish();
        h.wait(_timeout * 3);
        expect(h.state, isA<WebRtcConnected>());
        expect(h.failures, 0);
      });
    });

    test('8b. connected and the expiry in the same instant: the connection '
        'reported first wins', () {
      onClock((h) {
        h.negotiate();
        // Armed before the watchdog's, for the same instant: it goes first.
        Timer(_timeout, () {
          h.peer
            ..emitPeerState(WebRtcPeerConnectionState.connected)
            ..emitControlChannelState(WebRtcDataChannelState.open);
        });
        h.answer();
        h.wait(_timeout);
        expect(h.state, isA<WebRtcConnected>());
        expect(h.failures, 0);
      });
    });

    test('23, 24. no track, no first frame and no picture on a hidden tab '
        'are not a timeout', () {
      onClock((h) {
        h.negotiateAndAnswer();
        h.establish();
        h.wait(_timeout * 2);
        expect(h.state.hasRemoteVideo, isFalse);

        h.peer.emitRemoteVideoTrack();
        h.run();
        h.bloc.add(
          const WebRtcRemotePictureChanged(
            remoteSessionId: _sessionId,
            isDisplayed: false,
          ),
        );
        h.run();
        h.wait(const Duration(minutes: 30));
        expect(h.state, isA<WebRtcConnected>());
        expect(h.failures, 0);
      });
    });

    test('13 (B). lost after it worked: ICE\'s and the recovery\'s, never '
        'the watchdog\'s', () {
      onClock((h) {
        h.negotiateAndAnswer();
        h.establish();
        h.peerState(WebRtcPeerConnectionState.disconnected);
        h.channel(WebRtcDataChannelState.closed);
        h.wait(_timeout * 4);
        expect(h.state, isA<WebRtcInterrupted>());
        expect(h.peer.isClosed, isFalse);

        h.peerState(WebRtcPeerConnectionState.failed);
        final failed = h.state as WebRtcFailed;
        expect(failed.reason, WebRtcFailureReason.connectionFailed);
        expect(failed.timeout, isNull);
        expect(failed.hasStalled, isFalse);
      });
    });
  });

  group('one verdict per negotiation', () {
    test('9. connected after the timeout changes nothing', () {
      onClock((h) {
        h.negotiateAndAnswer();
        final stalled = h.peer;
        h.wait(_timeout);
        h.peerState(WebRtcPeerConnectionState.connected, stalled);
        stalled.emitControlChannelState(WebRtcDataChannelState.open);
        h.run();
        h.expectTimedOut(WebRtcStall.noLocalCandidates);
        expect(h.state.isControlChannelOpen, isFalse);
      });
    });

    test('10. failed and the timeout at once: one failure', () {
      for (final failsFirst in [true, false]) {
        onClock((h) {
          h.negotiateAndAnswer();
          final peer = h.peer;
          if (failsFirst) {
            peer.emitPeerState(WebRtcPeerConnectionState.failed);
            h.time.elapse(_timeout);
          } else {
            h.time.elapse(_timeout);
            peer.emitPeerState(WebRtcPeerConnectionState.failed);
          }
          h.run();
          expect(h.failures, 1);
          expect(peer.closeCount, 1);
          expect(
            (h.state as WebRtcFailed).reason,
            failsFirst
                ? WebRtcFailureReason.connectionFailed
                : WebRtcFailureReason.establishmentTimedOut,
          );
        });
      }
    });

    test('12, 13. the time of a replaced negotiation never reaches the next '
        'one', () {
      onClock((h) {
        h.negotiateAndAnswer();
        final old = h.peer;
        h.wait(const Duration(seconds: 15));
        h.peerState(WebRtcPeerConnectionState.failed);
        h.negotiateAndAnswer(recovery: true);
        expect(h.time.pendingTimers, hasLength(1));

        // Where the old one would have ended.
        h.wait(const Duration(seconds: 5));
        expect(h.state, isA<WebRtcConnecting>());
        old
          ..emitPeerState(WebRtcPeerConnectionState.failed)
          ..emitIceState(WebRtcIceConnectionState.failed);
        h.run();
        expect(h.state, isA<WebRtcConnecting>());
        expect(h.peer.isClosed, isFalse);

        // The new one has its own, whole.
        h.wait(const Duration(seconds: 15) - _instant);
        expect(h.state, isA<WebRtcConnecting>());
        h.wait(_instant);
        h.expectTimedOut(WebRtcStall.noLocalCandidates);
      });
    });

    test('11. two in a row are told apart, and the first that works clears '
        'them', () {
      onClock((h) {
        h.negotiateAndAnswer();
        h.wait(_timeout);
        expect((h.state as WebRtcFailed).timeout!.attempt, 1);

        h.negotiate(recovery: true);
        // What is going on now is a retry of that.
        expect(h.state, isA<WebRtcConnecting>());
        expect(h.state.hasStalled, isTrue);
        h.answer();
        h.wait(_timeout);
        final second = (h.state as WebRtcFailed).timeout!;
        expect(second.attempt, 2);
        expect(second.generation, greaterThan(1));

        h.negotiateAndAnswer(recovery: true);
        h.establish();
        expect(h.state, isA<WebRtcConnected>());
        expect(h.state.hasStalled, isFalse);
        expect(log.last, contains('established gen=5 attempt=3'));
      });
    });

    test('28, 29. asking again while one is under way adds no timer and no '
        'offer', () {
      onClock((h) {
        h.negotiateAndAnswer();
        for (var i = 0; i < 5; i++) {
          h.negotiate();
          h.bloc.add(const WebRtcPeerArrived(_sessionId));
          h.run();
        }
        expect(h.time.pendingTimers, hasLength(1));
        expect(h.peers.sessions, hasLength(1));
        expect(h.signaling.sentOffers, hasLength(1));
      });
    });
  });

  group('whatever ends the negotiation takes its time with it', () {
    void ends(
      String name,
      void Function(_Harness h) end, {
      bool isReleaseVisible = true,
    }) {
      for (final phase in ['preparing', 'awaiting the answer', 'connecting']) {
        test('$name, while $phase', () {
          onClock((h) {
            final gate = Completer<void>();
            if (phase == 'preparing') h.signaling.offerGate = gate.future;
            h.negotiate();
            if (phase == 'connecting') h.answer();
            expect(h.bloc.isWatched, isTrue);
            h.wait(const Duration(seconds: 5));

            end(h);
            h.run();
            expect(h.bloc.isWatched, isFalse);
            expect(h.time.pendingTimers, isEmpty);
            final before = h.states.length;
            h.wait(const Duration(minutes: 5));
            expect(h.failures, 0);
            expect(h.states, hasLength(before));
            if (isReleaseVisible) expect(h.peer.isClosed, isTrue);
            gate.complete();
            h.run();
          });
        });
      }
    }

    // 15 logout, 16 revocation, 17 FINALIZAR and 18 CLOSED all arrive here
    // as this one event: see technician_console_watchdog_test.dart.
    ends(
      '15-18. the session over',
      (h) => h.bloc.add(const WebRtcSessionTerminated()),
    );
    ends(
      '19. the signaling room lost',
      (h) => h.bloc.add(const WebRtcSignalingLost()),
    );
    ends(
      '14. the peer connection closed',
      (h) => h.peer.emitPeerState(WebRtcPeerConnectionState.closed),
    );
    ends(
      'the BLoC closed',
      (h) => h.bloc.close(),
      isReleaseVisible: false, // See _Harness.dispose.
    );

    test('the session over is told apart from a timeout in the log', () {
      onClock((h) {
        h.negotiateAndAnswer();
        h.bloc.add(const WebRtcSessionTerminated());
        h.run();
        expect(
          log,
          contains(
            endsWith('negotiation ended with its session gen=1 $_sessionId'),
          ),
        );
        expect(log.where((line) => line.contains('timed out')), isEmpty);
      });
    });

    test('the session over while the previous peer was being released: '
        'nothing is prepared', () {
      onClock((h) {
        h.negotiate();
        h.wait(_answerDeadline);
        final release = Completer<void>();
        h.peer.closeGate = release.future;
        h.bloc.add(
          const WebRtcNegotiationRequested(
            _sessionId,
            replacesUnansweredOffer: true,
            isRecovery: true,
          ),
        );
        h.run();
        h.bloc.add(const WebRtcSessionTerminated());
        h.run();
        release.complete();
        h.run();
        expect(h.state, isA<WebRtcIdle>());
        expect(h.bloc.isWatched, isFalse);
        expect(h.peers.sessions, hasLength(1));
      });
    });

    test('another session starts from nothing', () {
      onClock((h) {
        h.negotiateAndAnswer();
        h.wait(_timeout);
        h.negotiate(id: _otherSessionId);
        expect(h.state.remoteSessionId, _otherSessionId);
        expect(h.state.hasStalled, isFalse);
      });
    });
  });

  group('the log', () {
    test('says what is needed to tell one block from another, and nothing '
        'about addresses or SDP', () {
      onClock((h) {
        h.negotiate();
        h.peer.emitLocalCandidate(
          'candidate:1 1 udp 2122260223 192.168.1.57 54321 typ host',
        );
        h.run();
        h.signaling
          ..emitAnswer(_sessionId, sdp: 'v=0 c=IN IP4 192.168.1.80 secret')
          ..emitIceCandidate(
            _sessionId,
            'candidate:2 1 udp 2122260223 192.168.1.80 41000 typ host',
          );
        h.run();
        h.iceState(WebRtcIceConnectionState.checking);
        h.peerState(WebRtcPeerConnectionState.connecting);
        h.wait(_timeout);

        expect(
          log.singleWhere((line) => line.contains('timed out')),
          endsWith(
            'webrtc negotiation timed out gen=1 attempt=1 phase=transport '
            'stall=iceChecking peer=connecting ice=checking localCandidates=1 '
            'remoteCandidates=1 after=20000ms $_sessionId',
          ),
        );
        for (final forbidden in ['192.168', 'candidate:', 'v=0', 'secret']) {
          expect(log.join('\n'), isNot(contains(forbidden)));
          expect('${h.state}', isNot(contains(forbidden)));
        }
      });
    });
  });
}
