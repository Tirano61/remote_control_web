import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/ice_configuration_answer.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/issued_ice_configuration.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_ice_configuration.dart';
import 'package:remote_control_web/features/webrtc/domain/services/ice_configuration_source.dart';
import 'package:remote_control_web/features/webrtc/domain/services/remote_session_ice_configurations.dart';

import '../../../support/ice_configuration_test_doubles.dart';

const _session = '3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10';
const _otherSession = '9a0f3d1b-4c88-9e64-6f2a-5c7e8b103d1b';
const _timeout = RemoteSessionIceConfigurations.defaultTimeout;
const _margin = RemoteSessionIceConfigurations.defaultReuseMargin;
const _instant = Duration(milliseconds: 1);

class _Harness {
  _Harness(this.time, {WebRtcIceConfiguration? development}) {
    source = RemoteSessionIceConfigurations(
      repository: backend,
      whenBackendHasNone: development ?? const WebRtcIceConfiguration(),
      clock: () => time.elapsed - asleep,
      wallClock: () => _start.add(time.elapsed + wallDrift),
    );
  }

  static final _start = DateTime.utc(2026, 12, 15, 9);

  final FakeAsync time;
  final backend = FakeIceConfigurationRepository();
  late final RemoteSessionIceConfigurations source;

  /// How far the wall clock was moved by somebody.
  Duration wallDrift = Duration.zero;

  /// For how long the monotonic clock stood still with the computer asleep.
  Duration asleep = Duration.zero;

  void run() => time.flushMicrotasks();

  /// What `obtain` ended in, or `null` while it has not.
  IceConfigurationOutcome? Function() ask([String id = _session]) {
    IceConfigurationOutcome? outcome;
    unawaited(source.obtain(id).then((value) => outcome = value));
    run();
    return () => outcome;
  }

  IceConfigurationOutcome obtain([String id = _session]) => ask(id)()!;

  void answers(IceConfigurationAnswer answer) =>
      backend.onRequest = (_, _) => answer;

  void issues({Duration ttl = const Duration(hours: 1)}) =>
      backend.onRequest = (id, request) =>
          IceConfigurationIssued(issuedTurn(id, request, ttl: ttl));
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

  void onClock(
    void Function(_Harness h) body, {
    WebRtcIceConfiguration? development,
  }) => fakeAsync((time) {
    final harness = _Harness(time, development: development);
    body(harness);
    harness.source.forget();
    harness.run();
    expect(time.pendingTimers, isEmpty, reason: 'a timer was left');
    for (final line in log) {
      expect(line, isNot(contains('secret')));
      expect(line, isNot(contains(turnHost)));
    }
  });

  IceConfigurationReady ready(int n) =>
      IceConfigurationReady(turnConfiguration(n));
  const notObtained = IceConfigurationNotObtained();
  const unavailable = IceConfigurationUnavailable();

  group('asking', () {
    test('every negotiation asks, and gets what was issued to it', () {
      onClock((h) {
        h.issues();
        expect(h.obtain(), ready(1));
        expect(h.obtain(), ready(2));
        expect(h.backend.requests, [_session, _session]);
      });
    });

    test('nothing is renewed on its own', () {
      onClock((h) {
        h
          ..issues(ttl: const Duration(minutes: 5))
          ..obtain();
        h.time.elapse(const Duration(hours: 3));
        expect(h.backend.requests, hasLength(1));
        expect(h.time.pendingTimers, isEmpty);
      });
    });

    test('a backend with nothing configured is an answer: an empty list', () {
      onClock((h) {
        expect(
          h.obtain(),
          const IceConfigurationReady(WebRtcIceConfiguration()),
        );
      });
    });

    test('one request at a time: asking again abandons the previous one, '
        'and its answer goes nowhere', () {
      onClock((h) {
        h
          ..issues()
          ..backend.isHolding = true;
        final first = h.ask();
        final second = h.ask();

        expect(first(), const IceConfigurationAbandoned());
        expect(second(), isNull);
        expect(h.backend.cancelledCount, 1);
        expect(h.backend.inFlight, 1);

        h.backend.release();
        h.run();
        expect(second(), ready(2));
      });
    });

    test('abandoned: the request is cancelled and nothing of it is kept', () {
      onClock((h) {
        h
          ..issues()
          ..backend.isHolding = true;
        final outcome = h.ask();
        h.source.abandon();
        h.run();

        expect(outcome(), const IceConfigurationAbandoned());
        expect(h.backend.cancelledCount, 1);

        h.backend.isHolding = false;
        h.answers(unavailable);
        expect(h.obtain(), notObtained);
      });
    });
  });

  group('no answer', () {
    test('a request that hangs ends in its time, and is cancelled', () {
      onClock((h) {
        h.backend.isHolding = true;
        final outcome = h.ask();
        h.time.elapse(_timeout - _instant);
        expect(outcome(), isNull);
        h.time.elapse(_instant);
        expect(outcome(), notObtained);
        expect(h.backend.cancelledCount, 1);
      });
    });

    for (final answer in const [unavailable, IceConfigurationMalformed()]) {
      test('$answer: nothing is made up, and it is not asked again here', () {
        onClock(
          (h) {
            h.answers(answer);
            expect(h.obtain(), notObtained);
            h.time.elapse(const Duration(minutes: 10));
            expect(h.backend.requests, hasLength(1));
          },
          // Not even with a STUN server at hand.
          development: WebRtcIceConfiguration.fromStunUrl('stun:dev.example'),
        );
      });
    }

    test('what goes wrong unexpectedly is not a configuration either', () {
      onClock((h) {
        h.backend.onRequest = (_, _) => throw StateError('credential-secret');
        expect(h.obtain(), notObtained);
      });
    });
  });

  group('refused', () {
    for (final reason in IceConfigurationRefusal.values) {
      test('${reason.name}: final, and what was kept goes with it', () {
        onClock((h) {
          h
            ..issues()
            ..obtain()
            ..answers(IceConfigurationRefused(reason));
          expect(h.obtain(), IceConfigurationDenied(reason));

          // The credentials of before were valid for an hour. Not any more.
          h.answers(unavailable);
          expect(h.obtain(), notObtained);
        });
      });
    }
  });

  group('used again', () {
    test('the one of this session, while it is valid and the backend cannot '
        'answer', () {
      onClock((h) {
        h
          ..issues()
          ..obtain();
        h.time.elapse(const Duration(minutes: 30));

        h.answers(unavailable);
        expect(h.obtain(), ready(1));
        h.answers(const IceConfigurationMalformed());
        expect(h.obtain(), ready(1));
        h.backend.isHolding = true;
        final slow = h.ask();
        h.time.elapse(_timeout);
        expect(slow(), ready(1));
        // It was asked for every time.
        expect(h.backend.requests, hasLength(4));
      });
    });

    for (final (left, isUsed) in [
      (_margin + _instant, true),
      (_margin, false),
      (Duration.zero, false),
    ]) {
      test('with ${left.inMilliseconds} ms of validity left: $isUsed', () {
        onClock((h) {
          h
            ..issues(ttl: const Duration(minutes: 10))
            ..obtain()
            ..answers(unavailable);
          h.time.elapse(const Duration(minutes: 10) - left);
          expect(h.obtain(), isUsed ? ready(1) : notObtained);
        });
      });
    }

    test('the time the request took is not validity', () {
      onClock((h) {
        h
          ..issues(ttl: const Duration(minutes: 5))
          ..backend.isHolding = true
          ..ask();
        h.time.elapse(const Duration(seconds: 7));
        h.backend.release();
        h.run();

        h.answers(unavailable);
        // Three minutes since it left, and seven seconds less since it came.
        h.time.elapse(const Duration(minutes: 3) - const Duration(seconds: 7));
        expect(h.obtain(), notObtained);
      });
    });

    test('not for another session, not even when coming back to the first', () {
      onClock((h) {
        h
          ..issues()
          ..obtain()
          ..answers(unavailable);
        expect(h.obtain(_otherSession), notObtained);
        expect(h.obtain(), notObtained);
      });
    });

    test('not after the authority behind it was withdrawn', () {
      onClock((h) {
        h
          ..issues()
          ..obtain()
          ..source.forget()
          ..answers(unavailable);
        expect(h.obtain(), notObtained);
      });
    });

    test('one without credentials does not expire', () {
      onClock((h) {
        h.answers(
          const IceConfigurationIssued(
            IssuedIceConfiguration(
              remoteSessionId: _session,
              configuration: WebRtcIceConfiguration(
                iceServers: [
                  WebRtcIceServer(['stun:turn.example.net']),
                ],
              ),
            ),
          ),
        );
        final stun = h.obtain();
        h.time.elapse(const Duration(hours: 5));
        h.answers(unavailable);
        expect(h.obtain(), stun);
      });
    });
  });

  group('clocks', () {
    for (final drift in const [Duration(days: -900), Duration(days: 900)]) {
      test('a browser clock off by ${drift.inDays} days changes nothing', () {
        onClock((h) {
          h
            ..wallDrift = drift
            ..issues()
            ..obtain()
            ..answers(unavailable);
          h.time.elapse(const Duration(minutes: 30));
          expect(h.obtain(), ready(1));
          h.time.elapse(const Duration(minutes: 30));
          expect(h.obtain(), notObtained);
        });
      });
    }

    test('set back meanwhile: the credentials do not get younger', () {
      onClock((h) {
        h
          ..issues(ttl: const Duration(minutes: 10))
          ..obtain()
          ..answers(unavailable);
        h.time.elapse(const Duration(minutes: 9));
        h.wallDrift = const Duration(hours: -2);
        expect(h.obtain(), notObtained);
      });
    });

    test('a computer that slept: the clock that stood still is not '
        'believed', () {
      onClock((h) {
        h
          ..issues()
          ..obtain()
          ..answers(unavailable);
        h.time.elapse(const Duration(hours: 2));
        h.asleep = const Duration(hours: 2);
        expect(h.obtain(), notObtained);
      });
    });
  });

  group('429', () {
    const limited = IceConfigurationUnavailable(
      retryAfter: Duration(seconds: 3),
    );

    test('the next request waits for as long as the backend said', () {
      onClock((h) {
        h.answers(limited);
        expect(h.obtain(), notObtained);
        h.issues();
        final next = h.ask();
        h.time.elapse(const Duration(seconds: 3) - _instant);
        expect(h.backend.requests, hasLength(1));
        expect(next(), isNull);
        h.time.elapse(_instant);
        expect(h.backend.requests, hasLength(2));
        expect(next(), ready(2));
      });
    });

    test(
      "it counts for another session too: the limit is the technician's",
      () {
        onClock((h) {
          h
            ..answers(limited)
            ..obtain();
          final next = h.ask(_otherSession);
          expect(h.backend.requests, hasLength(1));
          h.source.abandon();
          h.run();
          expect(next(), const IceConfigurationAbandoned());
          expect(h.backend.requests, hasLength(1));
        });
      },
    );

    test('what is kept is used instead of waiting', () {
      onClock((h) {
        h
          ..issues()
          ..obtain()
          ..answers(limited);
        expect(h.obtain(), ready(1));
        expect(h.obtain(), ready(1));
        expect(h.backend.requests, hasLength(2));
      });
    });

    test('a wait longer than a negotiation has: not asked for, and not for '
        'ever', () {
      onClock((h) {
        h
          ..answers(
            const IceConfigurationUnavailable(retryAfter: Duration(days: 1)),
          )
          ..obtain()
          ..issues();
        expect(h.obtain(), notObtained);
        expect(h.backend.requests, hasLength(1));
        h.time.elapse(const Duration(seconds: 30));
        expect(h.obtain(), ready(2));
      });
    });

    test('the wait and the request share the time of one negotiation', () {
      onClock((h) {
        h
          ..answers(limited)
          ..obtain()
          ..backend.isHolding = true;
        final next = h.ask();
        h.time.elapse(_timeout - _instant);
        expect(next(), isNull);
        h.time.elapse(_instant);
        expect(next(), notObtained);
      });
    });
  });

  group('WEBRTC_STUN_URL', () {
    final development = WebRtcIceConfiguration.fromStunUrl('stun:dev.example');

    test('counts when the backend answered that it has none', () {
      onClock(
        (h) => expect(h.obtain(), IceConfigurationReady(development)),
        development: development,
      );
    });

    test('is ignored as soon as the backend has one, and never mixed', () {
      onClock((h) {
        h.issues();
        expect(h.obtain(), ready(1));
      }, development: development);
    });

    test('never covers for a refusal', () {
      onClock((h) {
        h.answers(
          const IceConfigurationRefused(IceConfigurationRefusal.notFound),
        );
        expect(
          h.obtain(),
          const IceConfigurationDenied(IceConfigurationRefusal.notFound),
        );
      }, development: development);
    });
  });
}
