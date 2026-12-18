import '../../../../core/error/result.dart';
import '../entities/user_list_request.dart';
import '../repositories/user_administration_repository.dart';

/// One page of accounts, filtered, sorted and paginated by the backend.
class LoadUsers {
  const LoadUsers({required UserAdministrationRepository repository})
    : _repository = repository;

  final UserAdministrationRepository _repository;

  Future<Result<UserPage>> call(UserListRequest request) =>
      _repository.loadUsers(request);
}
