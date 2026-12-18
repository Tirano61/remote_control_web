import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/enrollment_code.dart';
import 'package:remote_control_web/features/device_administration/domain/services/enrollment_code_validity.dart';

import '../../../support/device_administration_test_doubles.dart';

void main() {
  final issuedAt = DateTime.utc(2026, 12, 18, 12);
  const requestedAt = Duration(hours: 1);
  const answeredAt = Duration(hours: 1, seconds: 2);

  EnrollmentCode code({Duration lifetime = const Duration(minutes: 30)}) =>
      EnrollmentCode(
        deviceId: createdDeviceId,
        publicId: createdPublicId,
        value: secretCode,
        expiresAt: issuedAt.add(lifetime),
      );

  /// [clockError]: how far ahead of the backend this computer's clock is.
  EnrollmentCodeValidity received({
    EnrollmentCode? value,
    Duration clockError = Duration.zero,
  }) => EnrollmentCodeValidity.of(
    value ?? code(),
    requestedAt: requestedAt,
    now: issuedAt.add(const Duration(seconds: 2)).add(clockError),
    monotonicNow: answeredAt,
  );

  Duration left(
    EnrollmentCodeValidity validity, {
    required Duration after,
    Duration clockError = Duration.zero,
    Duration? monotonicAfter,
  }) => validity.remaining(
    now: issuedAt.add(const Duration(seconds: 2)).add(clockError).add(after),
    monotonicNow: answeredAt + (monotonicAfter ?? after),
  );

  test('with the clocks in agreement, it is expiresAt', () {
    final validity = received();

    expect(
      left(validity, after: Duration.zero),
      const Duration(minutes: 29, seconds: 58),
    );
    expect(
      left(validity, after: const Duration(minutes: 29, seconds: 57)),
      const Duration(seconds: 1),
    );
    expect(
      left(validity, after: const Duration(minutes: 29, seconds: 58)),
      Duration.zero,
    );
    expect(left(validity, after: const Duration(hours: 5)), Duration.zero);
  });

  test('a shorter lifetime decided by the backend is respected', () {
    final validity = received(
      value: code(lifetime: const Duration(minutes: 5)),
    );

    expect(
      left(validity, after: Duration.zero),
      const Duration(minutes: 4, seconds: 58),
    );
  });

  test('a clock that is behind never stretches the code', () {
    const error = Duration(minutes: -10);
    final validity = received(clockError: error);

    expect(
      left(validity, after: const Duration(minutes: 30), clockError: error),
      Duration.zero,
    );
  });

  test('a clock far ahead does not make a new code look expired', () {
    const error = Duration(hours: 3);
    final validity = received(clockError: error);

    expect(
      left(validity, after: Duration.zero, clockError: error),
      const Duration(minutes: 29, seconds: 58),
    );
  });

  test('moving the clock back does not bring an expired code back', () {
    final validity = received();

    expect(
      left(
        validity,
        after: const Duration(minutes: -20),
        monotonicAfter: const Duration(minutes: 31),
      ),
      Duration.zero,
    );
  });

  test('the time a computer slept counts, although its ticks stopped', () {
    final validity = received();

    expect(
      left(
        validity,
        after: const Duration(minutes: 45),
        monotonicAfter: const Duration(minutes: 1),
      ),
      Duration.zero,
    );
  });
}
