part of 'enrollment_code_cubit.dart';

sealed class EnrollmentCodeState extends Equatable {
  const EnrollmentCodeState();

  @override
  List<Object?> get props => const [];
}

/// No code was asked for. Opening the dialog never asks for one.
final class EnrollmentCodeNotRequested extends EnrollmentCodeState {
  const EnrollmentCodeNotRequested();
}

final class EnrollmentCodeIssuing extends EnrollmentCodeState {
  const EnrollmentCodeIssuing();
}

/// A code that is still good, and for how long.
final class EnrollmentCodeAvailable extends EnrollmentCodeState {
  const EnrollmentCodeAvailable({required this.code, required this.remaining});

  final EnrollmentCode code;
  final Duration remaining;

  @override
  List<Object?> get props => [code, remaining];

  @override
  String toString() =>
      'EnrollmentCodeAvailable(publicId: ${code.publicId}, '
      'remaining: $remaining)';
}

/// The code ran out. It is not kept: only that there was one.
final class EnrollmentCodeExpired extends EnrollmentCodeState {
  const EnrollmentCodeExpired();
}

/// The device was disabled: the backend invalidated the code for good, also if
/// the device is enabled again. It is not kept.
final class EnrollmentCodeInvalidated extends EnrollmentCodeState {
  const EnrollmentCodeInvalidated();
}

final class EnrollmentCodeFailed extends EnrollmentCodeState {
  const EnrollmentCodeFailed(this.failure);

  final Failure failure;

  /// The backend may have issued a code nobody will ever read — and with it,
  /// revoked the pending ones.
  bool get isOutcomeUnknown => failure.leavesOutcomeUnknown;

  @override
  List<Object?> get props => [failure];
}
