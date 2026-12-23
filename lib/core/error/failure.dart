import 'package:equatable/equatable.dart';

/// Application level error categories.
///
/// A [Failure] is what presentation is allowed to see. Transport details
/// (`DioException`, status codes, backend message strings, stack traces) never
/// leave the data layer.
sealed class Failure extends Equatable {
  const Failure(this.message);

  /// Human readable, user safe message.
  final String message;

  @override
  List<Object?> get props => [message];

  @override
  String toString() => '$runtimeType(message: $message)';
}

/// The server could not be reached: no connection, DNS failure, timeout.
///
/// `base` rather than `final` so that [TimeoutFailure] can refine it: every
/// `NetworkFailure()` pattern and `is NetworkFailure` check keeps treating a
/// timeout as the transient transport problem it is.
base class NetworkFailure extends Failure {
  const NetworkFailure([
    super.message = 'No se pudo conectar con el servidor.',
  ]);
}

/// A [NetworkFailure] caused by the server not answering in time.
///
/// Like any network failure it never ends the session.
final class TimeoutFailure extends NetworkFailure {
  const TimeoutFailure([
    super.message = 'El servidor tardó demasiado en responder.',
  ]);
}

/// Credentials are not valid, or the stored token is missing/expired/rejected.
///
/// Maps to HTTP 401.
final class AuthFailure extends Failure {
  const AuthFailure([
    super.message = 'La sesión no es válida. Inicia sesión nuevamente.',
  ]);
}

/// Authenticated, but not allowed to perform the action.
///
/// Maps to HTTP 403 and to the local technician-console role policy.
final class ForbiddenFailure extends Failure {
  const ForbiddenFailure([
    super.message = 'No tienes permisos para realizar esta acción.',
  ]);
}

/// The request was rejected by validation.
///
/// Maps to HTTP 400 and to local form validation.
///
/// `base` so that a feature can refine it with a documented reason.
base class ValidationFailure extends Failure {
  const ValidationFailure([
    super.message = 'Los datos enviados no son válidos.',
  ]);
}

/// The resource does not exist, or does not belong to the caller.
///
/// Maps to HTTP 404.
final class NotFoundFailure extends Failure {
  const NotFoundFailure([super.message = 'El recurso no existe.']);
}

/// The resource exists but its current state does not allow the transition.
///
/// Maps to HTTP 409.
///
/// `base` so that a feature can refine it with a documented reason.
base class ConflictFailure extends Failure {
  const ConflictFailure([
    super.message = 'La operación no es posible en el estado actual.',
  ]);
}

/// Unexpected server error.
///
/// Maps to HTTP 5xx and to any unclassified status code.
///
/// `base` rather than `final` so that [TooManyRequestsFailure] can refine it:
/// every `ServerFailure()` pattern keeps matching a `429`.
base class ServerFailure extends Failure {
  const ServerFailure([
    super.message = 'El servidor no pudo procesar la solicitud.',
  ]);
}

/// A [ServerFailure] that says the change **was** saved, and that the backend did
/// not finish revoking what it had to revoke in realtime (tokens, sockets).
/// Repeating the request is safe and completes it.
///
/// `base` so that each feature names its own documented code.
base class RevocationIncompleteFailure extends ServerFailure {
  const RevocationIncompleteFailure([
    super.message =
        'El cambio se guardó, pero el servidor no terminó de cortar las '
        'conexiones. Repítelo para completarlo.',
  ]);
}

/// A [ServerFailure] that says the request was turned away unprocessed: too
/// many were made.
///
/// Maps to HTTP 429 where an operation has to tell it apart, because nothing
/// was applied: waiting and asking again is safe.
///
/// `base` so that a feature can refine it with the wait the backend asked for.
base class TooManyRequestsFailure extends ServerFailure {
  const TooManyRequestsFailure([
    super.message =
        'El servidor recibió demasiadas solicitudes y no procesó esta. '
        'Espera unos segundos y vuelve a intentarlo.',
  ]);
}

/// The response could not be understood, or an unexpected client error happened.
final class UnexpectedFailure extends Failure {
  const UnexpectedFailure([super.message = 'Ocurrió un error inesperado.']);
}
