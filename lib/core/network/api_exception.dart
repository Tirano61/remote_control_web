/// Transport level errors raised by [ApiClient] implementations.
///
/// These never reach presentation: repositories translate them into
/// `Failure` values.
sealed class ApiException implements Exception {
  const ApiException();
}

/// The request never produced an HTTP response: no connection, DNS error,
/// timeout, cancelled request, browser/CORS transport error.
///
/// `base` rather than `final` so that [TimeoutApiException] can refine it:
/// every existing `NetworkApiException()` pattern keeps matching a timeout.
base class NetworkApiException extends ApiException {
  const NetworkApiException();

  @override
  String toString() => 'NetworkApiException';
}

/// A [NetworkApiException] that happened because the server did not answer in
/// time: the connection, the upload or the response exceeded its timeout.
///
/// It is still "no response", so nothing about the session can be concluded
/// from it; it only lets a screen say *slow* instead of *unreachable*.
final class TimeoutApiException extends NetworkApiException {
  const TimeoutApiException();

  @override
  String toString() => 'TimeoutApiException';
}

/// The server answered with a non 2xx status code.
///
/// Only the status code and the stable [code] are carried on purpose. Backend
/// `message` strings are not part of the contract and business logic must not
/// branch on them.
///
/// `base` so that [RateLimitedApiException] can refine it: a `429` is still
/// matched by every `HttpApiException(:final statusCode)`.
base class HttpApiException extends ApiException {
  const HttpApiException(this.statusCode, {this.code});

  final int statusCode;

  /// "Application error codes" of the contract, e.g. `USER_EMAIL_TAKEN`. Most
  /// errors have none.
  final String? code;

  @override
  String toString() => code == null
      ? 'HttpApiException(statusCode: $statusCode)'
      : 'HttpApiException(statusCode: $statusCode, code: $code)';
}

/// A `429` that says when the next request would be accepted.
///
/// Read from the documented `code` and `retryAfterSeconds` fields, never from
/// the message. A `429` without them is a plain [HttpApiException].
final class RateLimitedApiException extends HttpApiException {
  const RateLimitedApiException({
    required String super.code,
    required this.retryAfter,
  }) : super(429);

  final Duration retryAfter;

  @override
  String toString() =>
      'RateLimitedApiException($code, retryAfter: ${retryAfter.inSeconds} s)';
}

/// A 2xx response whose body did not have the documented shape.
final class MalformedResponseApiException extends ApiException {
  const MalformedResponseApiException([this.field]);

  /// Which documented field was missing or wrong, when the reader says so. Its
  /// name and position only: never what it held.
  final String? field;

  @override
  String toString() => field == null
      ? 'MalformedResponseApiException'
      : 'MalformedResponseApiException($field)';
}
