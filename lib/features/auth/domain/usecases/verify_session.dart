import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../entities/user_session.dart';
import '../repositories/auth_repository.dart';

/// What `GET /auth/check-status` said about a session already in use.
sealed class SessionVerificationOutcome {
  const SessionVerificationOutcome();
}

/// The backend accepted the stored User JWT, and the account may still use the
/// technician console. Nothing has to change.
final class SessionStillValid extends SessionVerificationOutcome {
  const SessionStillValid(this.session);

  final UserSession session;

  @override
  String toString() => 'SessionStillValid';
}

/// The backend no longer accepts this session. The stored User JWT is already
/// gone when this is returned: the only way back is a new login.
final class SessionRevoked extends SessionVerificationOutcome {
  const SessionRevoked(this.reason);

  final SessionRevocationReason reason;

  @override
  String toString() => 'SessionRevoked(${reason.name})';
}

enum SessionRevocationReason {
  /// `401`: the token is missing, invalid, expired, or from before a
  /// deactivation or reactivation of the account — or the account is
  /// inactive. `docs/backend/ENDPOINTS.md` makes these indistinguishable.
  tokenRejected,

  /// `200`, but the account answered no longer holds `admin` or `tecnico`,
  /// or is not active.
  accessWithdrawn,

  /// Nothing was stored any more: another tab signed out.
  noStoredToken,
}

/// The backend could not be asked, or did not answer in a way that decides
/// anything: a network failure, a timeout, a `5xx`, a `403`, a malformed
/// answer. **Not** a revocation: the session and its token are kept.
final class SessionUnverified extends SessionVerificationOutcome {
  const SessionUnverified(this.failure);

  final Failure failure;

  @override
  String toString() => 'SessionUnverified(${failure.runtimeType})';
}

/// Asks the backend whether the session in use is still valid.
///
/// It exists for the moments the console has a reason to doubt it — the
/// `/technicians` socket closed by the server, which is what a deactivation
/// of the technician looks like (`docs/backend/REALTIME.md`, "Technician
/// deactivation") — and keeps the evidence apart from the noise:
///
/// ```text
/// 401                         -> revoked (the token is dropped)
/// 200 without console access  -> revoked (the token is dropped)
/// 403, 5xx, network, timeout  -> unverified: nothing is concluded
/// 200 with console access     -> still valid
/// ```
///
/// `GET /auth/check-status` documents no `403`; one is still never read as a
/// revocation of the token.
class VerifySession {
  const VerifySession({required AuthRepository repository})
    : _repository = repository;

  final AuthRepository _repository;

  Future<SessionVerificationOutcome> call() async {
    final token = await _repository.readStoredToken();
    if (token == null || token.isEmpty) {
      return const SessionRevoked(SessionRevocationReason.noStoredToken);
    }

    final result = await _repository.checkStatus();
    switch (result) {
      case Failed<UserSession>(:final failure):
        // The repository already dropped the token on a 401, and only then.
        if (failure is AuthFailure) {
          return const SessionRevoked(SessionRevocationReason.tokenRejected);
        }
        return SessionUnverified(failure);
      case Success<UserSession>(:final value):
        if (value.user.canAccessTechnicianConsole) {
          return SessionStillValid(value);
        }
        await _repository.logOut();
        return const SessionRevoked(SessionRevocationReason.accessWithdrawn);
    }
  }
}
