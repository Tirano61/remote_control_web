import '../../../../core/error/result.dart';
import '../entities/administered_user.dart';
import '../repositories/user_administration_repository.dart';

/// Deletes an account for good.
///
/// A revocation the **backend** carries out before it answers: the account can
/// never sign in again, its tokens and connections are refused, its live
/// assistance is closed (`SYSTEM`) and the requests it held without one are
/// cancelled. Nothing of that is done, or undone, from here.
class DeleteUser {
  const DeleteUser({required UserAdministrationRepository repository})
    : _repository = repository;

  final UserAdministrationRepository _repository;

  Future<Result<void>> call(AdministeredUser user) =>
      _repository.deleteUser(id: user.id);
}
