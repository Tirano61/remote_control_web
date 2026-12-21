import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../entities/administered_user.dart';
import '../repositories/user_administration_repository.dart';
import '../validation/password_rules.dart';

/// Sets a new password for an account: a technician, another administrator, an
/// inactive one, or the administrator's own. Nothing invalid reaches the
/// backend, and nothing but the new password is sent: neither the previous one
/// of the account nor the administrator's is asked for.
///
/// It is a revocation the **backend** carries out before it answers: the
/// account's tokens are refused, its connections cut, and its live assistance
/// closed (`SYSTEM`). Nothing of that is done here.
class ChangeUserPassword {
  const ChangeUserPassword({
    required UserAdministrationRepository repository,
    PasswordRules rules = PasswordRules.administrativeChange,
  }) : _repository = repository,
       _rules = rules;

  final UserAdministrationRepository _repository;
  final PasswordRules _rules;

  /// [isOwnAccount]: [user] is the administrator who asks. The change then
  /// revokes this very session too.
  Future<Result<void>> call(
    AdministeredUser user, {
    required String newPassword,
    required bool isOwnAccount,
  }) async {
    final error = _rules.validate(newPassword);
    if (error != null) return Failed(ValidationFailure(error));

    return _repository.changeUserPassword(
      id: user.id,
      newPassword: newPassword,
      isOwnAccount: isOwnAccount,
    );
  }
}
