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
final class UserRevocationIncompleteFailure extends ServerFailure {
  const UserRevocationIncompleteFailure([
    super.message =
        'El cambio se guardó, pero el servidor no terminó de cortar las '
        'conexiones de la cuenta. Repítelo para completarlo.',
  ]);
}
