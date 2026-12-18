import 'package:equatable/equatable.dart';

/// The activation code of a device, as `POST /devices/:id/enrollment` returns
/// it — once: the backend only keeps a hash, so it can never be read again.
///
/// It is a secret while it is valid. It lives in memory, in the dialog that
/// shows it, and nowhere else: never persisted, never logged, and [toString]
/// does not include it.
class EnrollmentCode extends Equatable {
  const EnrollmentCode({
    required this.deviceId,
    required this.publicId,
    required this.value,
    required this.expiresAt,
  });

  /// How long a code lasts according to the contract. [expiresAt] is the
  /// authority; this only bounds it when this computer's clock is wrong (see
  /// `EnrollmentCodeValidity`).
  static const Duration documentedLifetime = Duration(minutes: 30);

  final String deviceId;
  final String publicId;

  /// Six digits.
  final String value;

  /// Backend instant (UTC) from which the code is no longer accepted.
  final DateTime expiresAt;

  @override
  List<Object?> get props => [deviceId, publicId, value, expiresAt];

  @override
  String toString() =>
      'EnrollmentCode(publicId: $publicId, value: <redacted>, '
      'expiresAt: $expiresAt)';
}
