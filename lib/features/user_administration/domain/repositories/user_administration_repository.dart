import '../../../../core/error/result.dart';
import '../entities/administered_user.dart';
import '../entities/new_user.dart';
import '../entities/user_list_request.dart';

/// The administrative operations on accounts, for an `admin` only.
///
/// There are three, because the backend has three: it offers no way to delete an
/// account nor to change the name, the email, the roles or the password of one.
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
}
