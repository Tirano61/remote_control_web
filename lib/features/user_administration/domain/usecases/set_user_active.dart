import '../../../../core/error/result.dart';
import '../entities/administered_user.dart';
import '../repositories/user_administration_repository.dart';

/// Activates or deactivates an account.
///
/// Deactivating is a revocation the **backend** carries out: it refuses the
/// tokens of the account, cuts its connections and ends its assistances
/// (`SYSTEM`). Nothing of that is done, or undone, from here.
class SetUserActive {
  const SetUserActive({required UserAdministrationRepository repository})
    : _repository = repository;

  final UserAdministrationRepository _repository;

  Future<Result<AdministeredUser>> call(
    AdministeredUser user, {
    required bool isActive,
  }) => _repository.setUserActive(id: user.id, isActive: isActive);
}
