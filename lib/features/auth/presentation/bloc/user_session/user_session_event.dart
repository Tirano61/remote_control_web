part of 'user_session_bloc.dart';

sealed class UserSessionEvent extends Equatable {
  const UserSessionEvent();

  @override
  List<Object?> get props => const [];
}

/// Application start: look for a persisted User JWT and validate it.
final class UserSessionStarted extends UserSessionEvent {
  const UserSessionStarted();
}

/// The user pressed "Reintentar" after a connection error.
final class UserSessionRetryRequested extends UserSessionEvent {
  const UserSessionRetryRequested();
}

/// The login form produced a valid session.
final class UserSessionSignedIn extends UserSessionEvent {
  const UserSessionSignedIn(this.session);

  final UserSession session;

  @override
  List<Object?> get props => [session];

  @override
  String toString() => 'UserSessionSignedIn(user: ${session.user.email})';
}

/// An authenticated request was rejected with a `401`.
///
/// There is no refresh token in the backend contract, so the only possible
/// recovery is a new login: the stored User JWT is dropped and the console goes
/// back to the login page. A `403` must never raise this event — being
/// authenticated without permission for one action leaves the session valid.
final class UserSessionInvalidated extends UserSessionEvent {
  const UserSessionInvalidated({
    this.notice = kSessionExpiredNotice,
    this.detail,
  });

  final String notice;

  /// What else the login page has to say, whatever the reason turns out to be:
  /// what happened to the assistance, which only the console knows.
  final String? detail;

  @override
  List<Object?> get props => [notice, detail];
}

/// Another tab of this browser profile changed the stored session, or may have.
///
/// All tabs share it. Whether it is still this user's is read locally: a renewed
/// token changes nothing and costs no request — asking the backend would renew
/// it again, and two tabs would answer each other for ever.
final class UserSessionStoreChanged extends UserSessionEvent {
  const UserSessionStoreChanged({this.detail});

  /// See [UserSessionInvalidated.detail].
  final String? detail;

  @override
  List<Object?> get props => [detail];
}

/// The user pressed "Cerrar sesión".
final class UserSessionSignOutRequested extends UserSessionEvent {
  const UserSessionSignOutRequested();
}

/// The backend answered, to a request of [session] itself, that it revoked that
/// session: its user changed the password of their own account
/// (`PATCH /auth/users/:id/password`, `docs/backend/ENDPOINTS.md`). Every token
/// the account had is refused from then on, the one of this tab included.
///
/// Unlike [UserSessionInvalidated] there is nothing to find out, so nothing is
/// asked: the refused token is dropped and the login page says [notice]. Only
/// [session] ends. One that took its place — a new login, here or in another
/// tab — is not touched, and an answer about it arriving late changes nothing.
///
/// If the session had already ended because the backend refused it — the
/// socket the change closed got there first — only [notice] replaces the
/// explanation, which was that same revocation.
final class UserSessionPasswordChanged extends UserSessionEvent {
  const UserSessionPasswordChanged({
    required this.session,
    required this.notice,
  });

  /// The session that sent the change.
  final UserSession session;
  final String notice;

  @override
  List<Object?> get props => [session, notice];

  @override
  String toString() => 'UserSessionPasswordChanged(user: ${session.user.id})';
}

/// The console has evidence that the User JWT may have been revoked — the
/// backend closed the `/technicians` socket on purpose, which is what a
/// deactivated technician sees (`docs/backend/REALTIME.md`) — or that the
/// account lost a role: an administrative request was answered `403`.
///
/// Evidence, not a verdict: `GET /auth/check-status` decides, and only a
/// `401` — or an account no longer allowed in the console — ends the session.
/// [noticeIfRevoked] is what the login page says then; the console composes
/// it, because it knows what happened to the assistance.
final class UserSessionVerificationRequested extends UserSessionEvent {
  const UserSessionVerificationRequested({
    this.noticeIfRevoked = kSessionExpiredNotice,
    this.detail,
  });

  final String noticeIfRevoked;

  /// See [UserSessionInvalidated.detail].
  final String? detail;

  @override
  List<Object?> get props => [noticeIfRevoked, detail];
}
