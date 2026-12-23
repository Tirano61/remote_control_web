import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/enrollment_code.dart';
import 'package:remote_control_web/features/device_administration/domain/repositories/device_administration_repository.dart';
import 'package:remote_control_web/features/device_administration/domain/usecases/issue_enrollment_code.dart';
import 'package:remote_control_web/features/device_administration/presentation/bloc/enrollment_code/enrollment_code_cubit.dart';
import 'package:remote_control_web/features/devices/domain/entities/device.dart';

import '../../../support/device_administration_test_doubles.dart';

/// Answers codes that expire 30 minutes after [issuedAt], on a fake clock.
class _Backend implements DeviceAdministrationRepository {
  _Backend(this.now);

  final DateTime Function() now;
  final List<String> issued = [];
  Failure? failure;
  Future<void>? gate;

  @override
  Future<Result<EnrollmentCode>> issueEnrollmentCode({
    required String deviceId,
  }) async {
    final code = '48271${issued.length}';
    issued.add(code);
    final pending = gate;
    if (pending != null) await pending;
    final current = failure;
    if (current != null) return Failed(current);
    return Success(
      EnrollmentCode(
        deviceId: deviceId,
        publicId: createdPublicId,
        value: code,
        expiresAt: now().add(const Duration(minutes: 30)),
      ),
    );
  }

  @override
  Future<Result<Device>> createDevice(DeviceFieldValues fields) =>
      throw UnimplementedError();

  @override
  Future<Result<Device>> setDeviceEnabled({
    required String id,
    required bool enabled,
  }) => throw UnimplementedError();

  @override
  Future<Result<Device>> updateDevice({
    required String id,
    required DeviceFieldValues changes,
  }) => throw UnimplementedError();

  @override
  Future<Result<void>> deleteDevice({required String id}) =>
      throw UnimplementedError();
}

void main() {
  /// Runs [body] on a clock that only moves when the test says so.
  void withClock(
    void Function(
      FakeAsync async,
      _Backend backend,
      EnrollmentCodeCubit cubit,
      List<int> reloads,
    )
    body,
  ) => fakeAsync((async) {
    final start = DateTime.utc(2026, 12, 18, 12);
    DateTime now() => start.add(async.elapsed);
    final backend = _Backend(now);
    final reloads = <int>[];
    final cubit = EnrollmentCodeCubit(
      deviceId: createdDeviceId,
      issueEnrollmentCode: IssueEnrollmentCode(repository: backend),
      onDevicesChanged: () => reloads.add(1),
      now: now,
      monotonicClock: () => async.elapsed,
    );
    body(async, backend, cubit, reloads);
    unawaited(cubit.close());
    async.flushMicrotasks();
    // No timer outlives the dialog.
    expect(async.periodicTimerCount, 0);
  });

  test('nothing is asked for until it is told to', () {
    withClock((async, backend, cubit, _) {
      async.elapse(const Duration(minutes: 1));

      expect(cubit.state, isA<EnrollmentCodeNotRequested>());
      expect(backend.issued, isEmpty);
    });
  });

  test('shows the code, counts down and drops it when it expires', () {
    withClock((async, backend, cubit, reloads) {
      cubit.issue();
      async.flushMicrotasks();
      final shown = cubit.state as EnrollmentCodeAvailable;
      expect(shown.code.value, '482710');
      expect(shown.remaining, const Duration(minutes: 30));

      async.elapse(const Duration(minutes: 1));
      expect(
        (cubit.state as EnrollmentCodeAvailable).remaining,
        const Duration(minutes: 29),
      );

      async.elapse(const Duration(minutes: 28, seconds: 59));
      expect(cubit.state, isA<EnrollmentCodeAvailable>());

      async.elapse(const Duration(seconds: 1));
      expect(cubit.state, isA<EnrollmentCodeExpired>());
      // The state that replaces it has no way back to the code.
      expect(cubit.state.props, isEmpty);
      expect(async.periodicTimerCount, 0);
      // Counting down makes no request of any kind.
      expect(backend.issued, hasLength(1));
      expect(reloads, isEmpty);
    });
  });

  test('a second request never replaces a code being issued or shown', () {
    withClock((async, backend, cubit, _) {
      final gate = Completer<void>();
      backend.gate = gate.future;
      cubit
        ..issue()
        ..issue();
      async.flushMicrotasks();
      expect(backend.issued, hasLength(1));

      gate.complete();
      async.flushMicrotasks();
      cubit.issue();
      async.flushMicrotasks();
      expect(backend.issued, hasLength(1));
      expect((cubit.state as EnrollmentCodeAvailable).code.value, '482710');
    });
  });

  test('after it expired, another one can be issued', () {
    withClock((async, backend, cubit, _) {
      cubit.issue();
      async.elapse(const Duration(minutes: 31));
      expect(cubit.state, isA<EnrollmentCodeExpired>());

      cubit.issue();
      async.flushMicrotasks();
      expect((cubit.state as EnrollmentCodeAvailable).code.value, '482711');
    });
  });

  test('closing forgets the code at once', () {
    withClock((async, backend, cubit, _) {
      cubit.issue();
      async.flushMicrotasks();
      expect(cubit.state, isA<EnrollmentCodeAvailable>());

      cubit.close();
      async.flushMicrotasks();

      expect(cubit.state, isA<EnrollmentCodeNotRequested>());
    });
  });

  test('a code that arrives after the dialog closed is discarded', () {
    withClock((async, backend, cubit, _) {
      final gate = Completer<void>();
      backend.gate = gate.future;
      cubit.issue();
      async.flushMicrotasks();

      cubit.close();
      gate.complete();
      async.elapse(const Duration(seconds: 5));

      expect(cubit.state, isA<EnrollmentCodeIssuing>());
      expect(cubit.state.props, isEmpty);
    });
  });

  test('a lost answer says that the code may have been issued', () {
    withClock((async, backend, cubit, reloads) {
      backend.failure = const TimeoutFailure();
      cubit.issue();
      async.flushMicrotasks();
      expect((cubit.state as EnrollmentCodeFailed).isOutcomeUnknown, isTrue);
      expect(reloads, hasLength(1));

      // The device was disabled meanwhile: known, and the list has to say it.
      backend.failure = const ValidationFailure();
      cubit.issue();
      async.flushMicrotasks();
      expect((cubit.state as EnrollmentCodeFailed).isOutcomeUnknown, isFalse);
      expect(reloads, hasLength(2));

      backend.failure = const TooManyRequestsFailure();
      cubit.issue();
      async.flushMicrotasks();
      expect(reloads, hasLength(2));
    });
  });

  group('the code never leaks', () {
    final code = EnrollmentCode(
      deviceId: createdDeviceId,
      publicId: createdPublicId,
      value: secretCode,
      expiresAt: DateTime.utc(2026, 12, 18, 12, 30),
    );

    test('through toString', () {
      for (final text in [
        code.toString(),
        Success(code).toString(),
        EnrollmentCodeAvailable(
          code: code,
          remaining: const Duration(minutes: 3),
        ).toString(),
      ]) {
        expect(text, isNot(contains(secretCode)));
      }
      expect(code.toString(), contains('redacted'));
    });

    test('through the debug log of a whole life of a code', () {
      final printed = <String>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add(message ?? '');
      addTearDown(() => debugPrint = original);

      runZoned(
        () => withClock((async, backend, cubit, _) {
          cubit.stream.listen((state) => printed.add(state.toString()));
          cubit.issue();
          async.elapse(const Duration(minutes: 31));
        }),
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => printed.add(line),
        ),
      );

      expect(printed, isNotEmpty);
      expect(printed.join('\n'), isNot(contains('482710')));
    });
  });
}
