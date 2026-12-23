import '../../../../core/error/failure.dart';

/// `400` with `USER_EMAIL_TAKEN`: nothing was created.
final class UserEmailTakenFailure extends ValidationFailure {
  const UserEmailTakenFailure([
    super.message =
        'Ya existe una cuenta con ese correo, activa o inactiva. Usa otro '
        'correo.',
  ]);
}

/// `500` with `USER_REVOCATION_INCOMPLETE`: the change **was** saved, and part of
/// the realtime revocation was not applied. Repeating it is safe, and finishes
/// it.
final class UserRevocationIncompleteFailure
    extends RevocationIncompleteFailure {
  const UserRevocationIncompleteFailure([
    super.message =
        'El cambio se guardó, pero el servidor no terminó de cortar las '
        'conexiones de la cuenta. Repítelo para completarlo.',
  ]);
}

/// What `404 USER_NOT_FOUND` says to a deletion: no account has that id any
/// more — another administrator deleted it. Nothing was applied by this request.
const NotFoundFailure kUserAlreadyDeleted = NotFoundFailure(
  'La cuenta ya no existe en el servidor: otro administrador pudo haberla '
  'eliminado.',
);

/// `409` with `LAST_ACTIVE_ADMIN` or `LAST_USER`: the backend always keeps an
/// active administrator, and an account. Nothing was applied.
///
/// Out of reach through the API today — the administrator who deletes is active
/// and is never the account deleted — but checked by the backend all the same.
final class UserDeletionProtectedFailure extends ConflictFailure {
  const UserDeletionProtectedFailure.lastActiveAdministrator()
    : super(
        'El servidor no eliminó la cuenta: el sistema tiene que conservar al '
        'menos un administrador activo. No cambió nada.',
      );

  const UserDeletionProtectedFailure.lastAccount()
    : super(
        'El servidor no eliminó la cuenta: el sistema tiene que conservar al '
        'menos una cuenta. No cambió nada.',
      );
}

/// `429` with `AUTH_RATE_LIMITED` from `PATCH /auth/users/:id/password`: too
/// many changes from this address. Nothing was changed, and the backend says
/// when the next one will be accepted.
final class PasswordChangeRateLimitedFailure extends TooManyRequestsFailure {
  PasswordChangeRateLimitedFailure(this.retryAfter)
    : super(
        'Se hicieron demasiados cambios de contraseña seguidos y el servidor '
        'no aplicó este. Espera ${_wait(retryAfter)} y vuelve a intentarlo.',
      );

  /// When the next change will be accepted.
  final Duration retryAfter;

  static String _wait(Duration duration) {
    final seconds = duration.inSeconds < 1 ? 1 : duration.inSeconds;
    if (seconds < 60) return seconds == 1 ? '1 segundo' : '$seconds segundos';
    final minutes = (seconds / 60).ceil();
    return minutes == 1 ? '1 minuto' : '$minutes minutos';
  }

  @override
  List<Object?> get props => [message, retryAfter];
}
