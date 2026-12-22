import '../../../../core/auth/user_token_provider.dart';
import '../../../../core/error/api_failure_mapper.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../../core/network/api_exception.dart';
import '../../domain/entities/administered_user.dart';
import '../../domain/entities/new_user.dart';
import '../../domain/entities/user_list_request.dart';
import '../../domain/failures/user_administration_failures.dart';
import '../../domain/repositories/user_administration_repository.dart';
import '../datasources/user_administration_remote_data_source.dart';

/// Implements the administration of accounts on top of REST.
///
/// The only place of its feature that handles the User JWT: the administrator's,
/// and nobody else's — the answers carry none.
class UserAdministrationRepositoryImpl implements UserAdministrationRepository {
  const UserAdministrationRepositoryImpl({
    required UserAdministrationRemoteDataSource remoteDataSource,
    required UserTokenProvider tokenProvider,
  }) : _remoteDataSource = remoteDataSource,
       _tokenProvider = tokenProvider;

  final UserAdministrationRemoteDataSource _remoteDataSource;
  final UserTokenProvider _tokenProvider;

  @override
  Future<Result<UserPage>> loadUsers(UserListRequest request) => _authenticated(
    (token) => _remoteDataSource.fetchUsers(request: request, token: token),
    onInvalid: const ValidationFailure(
      'El servidor rechazó la búsqueda. Cambia el texto o los filtros.',
    ),
  );

  @override
  Future<Result<AdministeredUser>> createUser(NewUser user) => _authenticated(
    (token) => _remoteDataSource.register(user: user, token: token),
    onInvalid: const ValidationFailure(
      'El servidor rechazó los datos de la cuenta. Revísalos y vuelve a '
      'intentarlo.',
    ),
  );

  @override
  Future<Result<AdministeredUser>> setUserActive({
    required String id,
    required bool isActive,
  }) => _authenticated(
    (token) =>
        _remoteDataSource.setActive(id: id, isActive: isActive, token: token),
    onInvalid: const ValidationFailure(
      'El servidor rechazó el cambio de estado de la cuenta.',
    ),
  );

  /// The answers of `docs/backend/ENDPOINTS.md`, "PATCH /auth/users/:id/password":
  ///
  /// ```text
  /// 204                             done
  /// 400                             nothing changed: the rules of the password
  /// 401, 403, 404                   as every administrative request
  /// 429 AUTH_RATE_LIMITED           nothing changed: wait retryAfterSeconds
  /// 500 USER_REVOCATION_INCOMPLETE  the password IS changed; repeating finishes
  ///                                 the revocation
  /// 500, network, timeout           not known here: the answer of a proxy and a
  ///                                 lost one look the same
  /// ```
  @override
  Future<Result<void>> changeUserPassword({
    required String id,
    required String newPassword,
    required bool isOwnAccount,
  }) async {
    final token = await _tokenProvider.currentToken();
    if (token == null || token.isEmpty) return const Failed(AuthFailure());

    try {
      await _remoteDataSource.changePassword(
        id: id,
        newPassword: newPassword,
        token: token,
      );
    } on ApiException catch (exception) {
      final failure = _passwordChangeFailure(exception);
      // The change was stored, and with it the generation of the tokens of the
      // account advanced: this one is refused from now on.
      if (isOwnAccount && failure is UserRevocationIncompleteFailure) {
        _tokenProvider.tokenRejected(token);
      }
      return Failed(failure);
    }
    // The backend revoked every token of the account before answering.
    if (isOwnAccount) _tokenProvider.tokenRejected(token);
    return const Success<void>(null);
  }

  Future<Result<T>> _authenticated<T>(
    Future<T> Function(String token) request, {
    required Failure onInvalid,
  }) async {
    final token = await _tokenProvider.currentToken();
    if (token == null || token.isEmpty) return const Failed(AuthFailure());

    try {
      return Success(await request(token));
    } on ApiException catch (exception) {
      return Failed(
        _documentedFailure(exception) ??
            _failureOf(exception, onInvalid: onInvalid),
      );
    }
  }

  static Failure _failureOf(
    ApiException exception, {
    required Failure onInvalid,
  }) => failureFromApiException(
    exception,
    overrides: (statusCode) => switch (statusCode) {
      400 => onInvalid,
      403 => const ForbiddenFailure(
        'El servidor no te autoriza a administrar usuarios.',
      ),
      404 => const NotFoundFailure('La cuenta ya no existe en el servidor.'),
      409 => const ConflictFailure(
        'El servidor no permite este cambio en el estado actual de la cuenta.',
      ),
      // Documented for any request, without a code: the reverse proxy.
      429 => const TooManyRequestsFailure(),
      _ => null,
    },
  );

  /// The errors the contract gives a stable code to.
  static Failure? _documentedFailure(ApiException exception) =>
      switch (exception) {
        HttpApiException(code: 'USER_EMAIL_TAKEN') =>
          const UserEmailTakenFailure(),
        HttpApiException(code: 'USER_SELF_DEACTIVATION') =>
          const ConflictFailure('No puedes desactivar tu propia cuenta.'),
        HttpApiException(code: 'USER_REVOCATION_INCOMPLETE') =>
          const UserRevocationIncompleteFailure(),
        _ => null,
      };

  static Failure _passwordChangeFailure(ApiException exception) =>
      switch (exception) {
        RateLimitedApiException(code: 'AUTH_RATE_LIMITED', :final retryAfter) =>
          PasswordChangeRateLimitedFailure(retryAfter),
        HttpApiException(code: 'USER_REVOCATION_INCOMPLETE') =>
          const UserRevocationIncompleteFailure(
            'La contraseña nueva quedó guardada, pero el servidor no terminó '
            'de cerrar las sesiones y conexiones de la cuenta. Repite el '
            'cambio para completarlo.',
          ),
        _ => _failureOf(
          exception,
          onInvalid: const ValidationFailure(
            'El servidor rechazó la contraseña nueva. Revisa que cumpla los '
            'requisitos.',
          ),
        ),
      };
}
