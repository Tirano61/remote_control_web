/// Read-only access to the User JWT of the session this tab shows.
///
/// Features other than `auth` need the token to authenticate their REST calls,
/// but they must not know where it is stored nor be able to change it. They
/// depend on this port; the composition root binds it to the auth feature, which
/// owns the only storage, so the token is never duplicated.
///
/// Only the data layer may use it. Presentation and domain never see the token.
abstract interface class UserTokenProvider {
  /// The current User JWT, or `null` when this tab has no session.
  ///
  /// The browser profile may hold the session of **another** user, signed in from
  /// another tab. That token is never answered here: an operation somebody
  /// started as one user must not be carried out as a different one.
  Future<String?> currentToken();

  /// The backend answered that it does not accept [token].
  ///
  /// What is dropped when the session ends is the token that was refused, never
  /// one stored since.
  void tokenRejected(String token);
}
