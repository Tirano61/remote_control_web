import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';
import 'package:remote_control_web/features/webrtc/domain/services/webrtc_negotiation_watchdog.dart';

const _configuration = Duration(seconds: 10);
const _establishment = Duration(seconds: 20);
const _answer = Duration(seconds: 30);
const _instant = Duration(milliseconds: 1);

/// The watchdog alone, on a clock the test moves.
class _Harness {
  _Harness(this.time, {bool hasConfiguration = true}) {
    watchdog = WebRtcNegotiationWatchdog(
      generation: 7,
      attempt: 2,
      configurationTimeout: _configuration,
      establishmentTimeout: _establishment,
      answerDeadline: _answer,
      clock: () => time.elapsed,
      onExpired: expired.add,
    );
    // Where every test but the ones about it starts.
    if (hasConfiguration) watchdog.configurationObtained();
  }

  final FakeAsync time;
  late final WebRtcNegotiationWatchdog watchdog;
  final List<int> expired = [];

  int get timers => time.pendingTimers.length;

  /// Whether an expiry was reported that still means something.
  bool get isDue => expired.isNotEmpty && watchdog.isDue(expired.last);
}

void main() {
  void onClock(void Function(_Harness h) body) => fakeAsync((time) {
    final harness = _Harness(time);
    body(harness);
    harness.watchdog.stop();
    expect(time.pendingTimers, isEmpty);
  });

  test('it runs from the beginning, without waiting for any event', () {
    onClock((h) {
      expect(h.watchdog.phase, WebRtcNegotiationPhase.offer);
      expect(h.watchdog.isRunning, isTrue);
      h.time.elapse(_establishment - _instant);
      expect(h.expired, isEmpty);
      h.time.elapse(_instant);
      expect(h.isDue, isTrue);
      expect(h.watchdog.report().stall, WebRtcStall.offerNotRelayed);
    });
  });

  group('the configuration', () {
    void onFreshClock(void Function(_Harness h) body) => fakeAsync((time) {
      final harness = _Harness(time, hasConfiguration: false);
      body(harness);
      harness.watchdog.stop();
      expect(time.pendingTimers, isEmpty);
    });

    test('is the first thing waited for, with its own time', () {
      onFreshClock((h) {
        expect(h.watchdog.phase, WebRtcNegotiationPhase.configuration);
        expect(h.timers, 1);
        h.time.elapse(_configuration - _instant);
        expect(h.expired, isEmpty);
        h.time.elapse(_instant);
        expect(h.isDue, isTrue);
        expect(h.watchdog.report().stall, WebRtcStall.configurationPending);
      });
    });

    test('does not take time from the offer', () {
      onFreshClock((h) {
        h.time.elapse(_configuration - _instant);
        h.watchdog.configurationObtained();
        expect(h.watchdog.phase, WebRtcNegotiationPhase.offer);
        expect(h.timers, 1);
        h.time.elapse(_establishment - _instant);
        expect(h.expired, isEmpty);
        h.time.elapse(_instant);
        expect(h.isDue, isTrue);
      });
    });

    test('obtained as its time ran out: the expiry means nothing any more', () {
      onFreshClock((h) {
        h.time.elapse(_configuration);
        expect(h.isDue, isTrue);
        h.watchdog.configurationObtained();
        expect(h.isDue, isFalse);
      });
    });

    test('said twice, or late, changes nothing', () {
      onFreshClock((h) {
        h.watchdog
          ..configurationObtained()
          ..offerRelayed()
          ..configurationObtained();
        expect(h.watchdog.phase, WebRtcNegotiationPhase.answer);
        h.watchdog
          ..stop()
          ..configurationObtained();
        expect(h.timers, 0);
      });
    });

    test('nothing of the offer can be skipped to without it', () {
      onFreshClock((h) {
        h.watchdog
          ..offerRelayed()
          ..answerTaken();
        expect(h.watchdog.phase, WebRtcNegotiationPhase.configuration);
      });
    });
  });

  test('every phase has its own time, and there is never more than one', () {
    onClock((h) {
      expect(h.timers, 1);
      h.time.elapse(const Duration(seconds: 9));
      h.watchdog.offerRelayed();
      expect(h.watchdog.phase, WebRtcNegotiationPhase.answer);
      expect(h.timers, 1);

      // The tablet's user has the whole answer deadline, not what is left.
      h.time.elapse(_answer - _instant);
      expect(h.expired, isEmpty);
      h.watchdog.answerTaken();
      expect(h.watchdog.phase, WebRtcNegotiationPhase.transport);
      expect(h.timers, 1);

      h.time.elapse(_establishment - _instant);
      expect(h.expired, isEmpty);
      h.watchdog.peerConnectionChanged(WebRtcPeerConnectionState.connected);
      expect(h.watchdog.phase, WebRtcNegotiationPhase.channel);
      expect(h.timers, 1);

      h.watchdog.controlChannelChanged(WebRtcDataChannelState.open);
      expect(h.watchdog.isEstablished, isTrue);
      expect(h.timers, 0);
    });
  });

  test('connecting and checking are not progress: they buy no time', () {
    onClock((h) {
      h.watchdog
        ..offerRelayed()
        ..answerTaken();
      h.time.elapse(const Duration(seconds: 10));
      h.watchdog
        ..iceConnectionChanged(WebRtcIceConnectionState.checking)
        ..peerConnectionChanged(WebRtcPeerConnectionState.connecting);
      h.time.elapse(const Duration(seconds: 10));
      expect(h.isDue, isTrue);
    });
  });

  test('working is connected AND control open, in either order', () {
    onClock((h) {
      h.watchdog
        ..offerRelayed()
        ..answerTaken();
      expect(
        h.watchdog.controlChannelChanged(WebRtcDataChannelState.open),
        isFalse,
      );
      expect(h.watchdog.isEstablished, isFalse);
      expect(
        h.watchdog.peerConnectionChanged(WebRtcPeerConnectionState.connected),
        isTrue,
      );
      expect(h.watchdog.isEstablished, isTrue);
      // Said once.
      expect(
        h.watchdog.controlChannelChanged(WebRtcDataChannelState.open),
        isFalse,
      );
    });
  });

  test('once it worked it never watches again, whatever it loses', () {
    onClock((h) {
      h.watchdog
        ..offerRelayed()
        ..answerTaken()
        ..peerConnectionChanged(WebRtcPeerConnectionState.connected)
        ..controlChannelChanged(WebRtcDataChannelState.open)
        ..peerConnectionChanged(WebRtcPeerConnectionState.disconnected)
        ..controlChannelChanged(WebRtcDataChannelState.closed)
        ..peerConnectionChanged(WebRtcPeerConnectionState.connected)
        ..answerTaken()
        ..offerRelayed();
      expect(h.timers, 0);
      h.time.elapse(const Duration(hours: 1));
      expect(h.expired, isEmpty);
    });
  });

  test('a connection lost before its channel opened is ICE\'s until it is '
      'back', () {
    onClock((h) {
      h.watchdog
        ..offerRelayed()
        ..answerTaken()
        ..peerConnectionChanged(WebRtcPeerConnectionState.connected)
        ..peerConnectionChanged(WebRtcPeerConnectionState.disconnected);
      expect(h.watchdog.isRunning, isFalse);
      h.time.elapse(_establishment * 2);
      expect(h.expired, isEmpty);

      h.watchdog.peerConnectionChanged(WebRtcPeerConnectionState.connected);
      h.time.elapse(_establishment);
      expect(h.isDue, isTrue);
      expect(h.watchdog.report().stall, WebRtcStall.controlChannel);
    });
  });

  test('an expiry overtaken by what happened meanwhile is not due', () {
    onClock((h) {
      h.watchdog
        ..offerRelayed()
        ..answerTaken();
      h.time.elapse(_establishment);
      expect(h.isDue, isTrue);
      // Reported, not judged yet, and the peers connect.
      h.watchdog.peerConnectionChanged(WebRtcPeerConnectionState.connected);
      expect(h.isDue, isFalse);
    });
  });

  test('stopped, nothing it hears starts it again', () {
    onClock((h) {
      h.watchdog.stop();
      h.watchdog
        ..offerRelayed()
        ..answerTaken()
        ..peerConnectionChanged(WebRtcPeerConnectionState.connected)
        ..controlChannelChanged(WebRtcDataChannelState.open);
      expect(h.watchdog.isEstablished, isFalse);
      expect(h.timers, 0);
      h.time.elapse(const Duration(hours: 1));
      expect(h.expired, isEmpty);
    });
  });

  group('where it was stuck', () {
    WebRtcStall stallOf(void Function(WebRtcNegotiationWatchdog w) body) {
      late WebRtcStall stall;
      onClock((h) {
        h.watchdog
          ..offerRelayed()
          ..answerTaken();
        body(h.watchdog);
        stall = h.watchdog.report().stall;
      });
      return stall;
    }

    test('no local candidate at all (relay refused or unreachable)', () {
      expect(
        stallOf((w) => w.remoteCandidateReceived()),
        WebRtcStall.noLocalCandidates,
      );
    });

    test('candidates, and ICE that never started', () {
      expect(
        stallOf((w) => w.localCandidateGathered()),
        WebRtcStall.iceNotStarted,
      );
    });

    test('checking, interrupted, and DTLS', () {
      expect(
        stallOf(
          (w) => w.iceConnectionChanged(WebRtcIceConnectionState.checking),
        ),
        WebRtcStall.iceChecking,
      );
      expect(
        stallOf(
          (w) => w.iceConnectionChanged(WebRtcIceConnectionState.disconnected),
        ),
        WebRtcStall.iceInterrupted,
      );
      for (final state in [
        WebRtcIceConnectionState.connected,
        WebRtcIceConnectionState.completed,
      ]) {
        expect(
          stallOf((w) => w.iceConnectionChanged(state)),
          WebRtcStall.secureTransport,
        );
      }
    });
  });

  test('the report says what is safe to say, on the monotonic clock', () {
    onClock((h) {
      h.time.elapse(const Duration(seconds: 1));
      h.watchdog.offerRelayed();
      h.time.elapse(const Duration(seconds: 2));
      h.watchdog
        ..answerTaken()
        ..localCandidateGathered()
        ..remoteCandidateReceived()
        ..remoteCandidateReceived()
        ..iceConnectionChanged(WebRtcIceConnectionState.checking)
        ..peerConnectionChanged(WebRtcPeerConnectionState.connecting);
      h.time.elapse(_establishment);

      expect(
        h.watchdog.report().toString(),
        'gen=7 attempt=2 phase=transport stall=iceChecking peer=connecting '
        'ice=checking localCandidates=1 remoteCandidates=2 after=23000ms',
      );
    });
  });
}
