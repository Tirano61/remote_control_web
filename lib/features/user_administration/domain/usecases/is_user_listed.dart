import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../../core/pagination/paged_result.dart';
import '../entities/administered_user.dart';
import '../entities/user_list_request.dart';
import '../repositories/user_administration_repository.dart';

/// Whether `GET /auth/users` still lists [AdministeredUser]: after a deletion
/// whose answer was lost, the only way to know whether it was applied. A
/// deleted account is never listed again; one that is still listed was not
/// deleted.
///
/// It looks for the email, whatever the list on screen is filtered by, and
/// decides by the id: a new account may have been created with the same email.
class IsUserListed {
  const IsUserListed({required UserAdministrationRepository repository})
    : _repository = repository;

  final UserAdministrationRepository _repository;

  /// Most accounts one page can bring: the maximum of the contract.
  static const int pageSize = 100;

  Future<Result<bool>> call(AdministeredUser user) async {
    final email = user.email.trim();
    final request = UserListRequest(
      // `search` is part of the email; a prefix of an email that is too long
      // to be searched whole still finds it.
      filters: UserFilters(
        search: email.length > UserFilters.maxSearchLength
            ? email.substring(0, UserFilters.maxSearchLength)
            : email,
      ),
      page: PagedResult.minPage,
      limit: pageSize,
    );
    switch (await _repository.loadUsers(request)) {
      case Success(value: final page):
        if (page.items.any((listed) => listed.id == user.id)) {
          return const Success(true);
        }
        // Every account that matches was on this page: it is not listed.
        if (page.total <= page.items.length) return const Success(false);
        return const Failed(
          UnexpectedFailure(
            'Hay demasiadas cuentas parecidas para comprobarlo en el listado.',
          ),
        );
      case Failed(:final failure):
        return Failed(failure);
    }
  }
}
