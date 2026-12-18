import '../../../../core/error/result.dart';
import '../entities/user_session.dart';

/// Whose session the browser profile holds, as seen from this tab.
enum StoredSessionOwner {
  /// Nothing is stored: nobody signed in, or somebody signed out.
  nobody,

  /// The user this tab shows. The token may be another one — renewed, or of a
  /// new login of the same person — and that changes nothing here.
  thisUser,

  /// Anybody else: another tab signed in with another account.
  anotherUser,
}

/// Authentication boundary of the domain layer.
///
/// Implementations own both the REST calls and the persistence of the User JWT,
/// so BLoCs never touch the token storage directly.
///
/// The storage belongs to the browser profile and the session to one tab. No
/// operation here drops or replaces a token that is not this tab's.
abstract interface class AuthRepository {
  /// `POST /auth/login`. Nothing is stored: whether the account may use the
  /// console is decided first, and [keepSession] comes after.
  Future<Result<UserSession>> logIn({
    required String email,
    required String password,
  });

  /// Makes [session] the one of this tab, and stores its User JWT.
  Future<void> keepSession(UserSession session);

  Future<StoredSessionOwner> storedSessionOwner();

  /// Another tab may have changed what is stored.
  Stream<void> get storedSessionChanges;

  /// `GET /auth/check-status` with the persisted User JWT.
  ///
  /// On success the session is this tab's, and the renewed token returned by the
  /// backend replaces the stored one. On 401 the stored token is cleared. On a
  /// network failure the stored token is kept, so the user can retry.
  ///
  /// Returns a [Failed] with `AuthFailure` when nothing is stored, and when the
  /// stored session stopped being the one asked about before the answer.
  Future<Result<UserSession>> checkStatus();

  /// Ends the session of this tab and drops its stored token. There is no server
  /// side JWT invalidation in the current backend contract, so this is purely
  /// local.
  Future<void> logOut();

  /// The same after the backend refused the session. A token stored since the
  /// refused one is a newer login, and stays.
  Future<void> dropRejectedSession();
}
