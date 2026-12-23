import '../../../../core/error/result.dart';
import '../entities/administered_user.dart';
import '../entities/new_user.dart';
import '../entities/user_list_request.dart';

/// The administrative operations on accounts, for an `admin` only.
///
/// There are five, because the backend has five: it offers no way to change the
/// name, the email or the roles of an account.
abstract interface class UserAdministrationRepository {
  /// `GET /auth/users`.
  Future<Result<UserPage>> loadUsers(UserListRequest request);

  /// `POST /auth/register`. It signs nobody in: the answer is the account, and
  /// the session of the administrator is the one it was.
  Future<Result<AdministeredUser>> createUser(NewUser user);

  /// `PATCH /auth/users/:id`. Deactivating is a revocation, complete when the
  /// backend answers.
  Future<Result<AdministeredUser>> setUserActive({
    required String id,
    required bool isActive,
  });

  /// `PATCH /auth/users/:id/password`. It is a revocation too: when it
  /// succeeds, every token the account obtained with its previous password is
  /// already refused, and its live assistance closed (`SYSTEM`).
  ///
  /// [isOwnAccount]: the account is the administrator's, so the token this
  /// tab sent the change with is one of those. It is reported as refused, and
  /// only it: a token stored afterwards is a new login.
  Future<Result<void>> changeUserPassword({
    required String id,
    required String newPassword,
    required bool isOwnAccount,
  });

  /// `DELETE /auth/users/:id`. A logical deletion and a revocation, complete
  /// when the backend answers: the account loses every access for good, its live
  /// assistance is closed (`SYSTEM`) and its history is kept. Never the own
  /// account: the backend refuses it.
  Future<Result<void>> deleteUser({required String id});
}
