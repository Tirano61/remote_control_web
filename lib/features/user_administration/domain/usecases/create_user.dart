import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../entities/administered_user.dart';
import '../entities/new_user.dart';
import '../repositories/user_administration_repository.dart';
import '../validation/new_user_validator.dart';

/// Creates an account. Nothing invalid reaches the backend.
class CreateUser {
  const CreateUser({
    required UserAdministrationRepository repository,
    NewUserValidator validator = const NewUserValidator(),
  }) : _repository = repository,
       _validator = validator;

  final UserAdministrationRepository _repository;
  final NewUserValidator _validator;

  Future<Result<AdministeredUser>> call(NewUser typed) async {
    final error =
        _validator.validateFullName(typed.fullName) ??
        _validator.validateEmail(typed.email) ??
        _validator.validatePassword(typed.password) ??
        _validator.validateRoles(typed.roles);
    if (error != null) return Failed(ValidationFailure(error));

    return _repository.createUser(
      NewUser(
        fullName: NewUserValidator.normalizeFullName(typed.fullName),
        email: NewUserValidator.normalizeEmail(typed.email),
        password: typed.password,
        roles: typed.roles,
      ),
    );
  }
}
