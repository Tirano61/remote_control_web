import '../entities/enrollment_code.dart';

/// How long an activation code is still good for, as far as this computer can
/// tell. It errs on the short side: an expired code is never shown as valid.
///
/// `expiresAt` is on the backend's clock and the browser's may be wrong, so it
/// is bounded by what the contract documents: a code lasts 30 minutes from its
/// creation, which happened after the request was made. So
///
/// * a clock that is behind cannot stretch the code beyond those 30 minutes;
/// * a clock so far ahead that a code just created would already be expired is
///   not believed, and the 30 minutes apply;
/// * a clock that is moved, or a computer that slept, cannot stretch it
///   either: the time elapsed is the longer of what both clocks measured.
class EnrollmentCodeValidity {
  const EnrollmentCodeValidity._({
    required Duration lifetime,
    required DateTime receivedAt,
    required Duration receivedAtMonotonic,
  }) : _lifetime = lifetime,
       _receivedAt = receivedAt,
       _receivedAtMonotonic = receivedAtMonotonic;

  /// [requestedAt] and [monotonicNow] are readings of the same
  /// `MonotonicClock`, before the request and after the answer.
  factory EnrollmentCodeValidity.of(
    EnrollmentCode code, {
    required Duration requestedAt,
    required DateTime now,
    required Duration monotonicNow,
  }) {
    final longest =
        EnrollmentCode.documentedLifetime - (monotonicNow - requestedAt);
    final announced = code.expiresAt.difference(now);
    final isPlausible = announced > Duration.zero && announced <= longest;
    return EnrollmentCodeValidity._(
      lifetime: isPlausible ? announced : longest,
      receivedAt: now,
      receivedAtMonotonic: monotonicNow,
    );
  }

  final Duration _lifetime;
  final DateTime _receivedAt;
  final Duration _receivedAtMonotonic;

  /// Never negative. Zero means the code must no longer be shown.
  Duration remaining({required DateTime now, required Duration monotonicNow}) {
    final byWallClock = now.difference(_receivedAt);
    final byMonotonic = monotonicNow - _receivedAtMonotonic;
    final elapsed = byWallClock > byMonotonic ? byWallClock : byMonotonic;
    final remaining = _lifetime - elapsed;
    return remaining.isNegative ? Duration.zero : remaining;
  }
}
