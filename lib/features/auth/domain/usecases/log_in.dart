import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../entities/user_session.dart';
import '../repositories/auth_repository.dart';
import '../validation/credentials_validator.dart';

/// Message shown when a valid backend account is not allowed in this console.
const String kTechnicianConsoleAccessDeniedMessage =
    'Este usuario no tiene permisos para acceder al panel técnico.';

/// Authenticates a technician/admin and establishes the session.
///
/// Beyond the REST call it enforces the console access policy: an account
/// authenticated by the backend that holds neither `admin` nor `tecnico` gets no
/// session here. Its token is never stored, so the session another tab may have
/// is not touched either.
class LogIn {
  const LogIn({
    required AuthRepository repository,
    CredentialsValidator validator = const CredentialsValidator(),
  }) : _repository = repository,
       _validator = validator;

  final AuthRepository _repository;
  final CredentialsValidator _validator;

  Future<Result<UserSession>> call({
    required String email,
    required String password,
  }) async {
    final emailError = _validator.validateEmail(email);
    if (emailError != null) return Failed(ValidationFailure(emailError));

    final passwordError = _validator.validatePassword(password);
    if (passwordError != null) return Failed(ValidationFailure(passwordError));

    final result = await _repository.logIn(
      // The backend stores emails in lower case and compares them exactly.
      email: email.trim().toLowerCase(),
      password: password,
    );
    if (result case Success<UserSession>(value: final session)) {
      if (!session.user.canAccessTechnicianConsole) {
        return const Failed(
          ForbiddenFailure(kTechnicianConsoleAccessDeniedMessage),
        );
      }
      await _repository.keepSession(session);
    }
    return result;
  }
}
