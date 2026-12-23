import 'failure.dart';

/// What a failed write says about the write itself.
extension OperationOutcome on Failure {
  /// Whether the operation may have been applied although it failed here: the
  /// answer never arrived, came from something in between (a `502`, a `504`), or
  /// could not be read.
  ///
  /// A `500` of the backend documents that nothing was applied, but it cannot be
  /// told from a proxy's `5xx` without trusting the body, so it is treated the
  /// same: the list is read again and says which one it was.
  bool get leavesOutcomeUnknown => switch (this) {
    TooManyRequestsFailure() => false,
    // The backend said that it was applied: only its revocation is pending.
    RevocationIncompleteFailure() => false,
    NetworkFailure() || ServerFailure() || UnexpectedFailure() => true,
    _ => false,
  };

  /// Whether the list on screen is worth reading again after this failure: the
  /// outcome is unknown, or the answer contradicts that list (`400`, `403`,
  /// `404`, `409`). Not after a `401` — the session is over — nor a `429`, where one
  /// more request is the opposite of what was asked.
  bool get callsForReload =>
      this is! AuthFailure && this is! TooManyRequestsFailure;
}
