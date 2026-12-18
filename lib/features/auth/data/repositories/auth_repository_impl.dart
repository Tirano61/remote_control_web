import '../../../../core/auth/user_token_provider.dart';
import '../../../../core/error/api_failure_mapper.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../../core/network/api_exception.dart';
import '../../domain/entities/user_session.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../domain/storage/user_token_storage.dart';
import '../datasources/auth_remote_data_source.dart';

/// Implements the authentication boundary on top of the REST data source and
/// the token storage.
///
/// This is the only place that knows both, which keeps token persistence out of
/// BLoCs and widgets. It also knows whose session this tab shows, so it is what
/// hands the token to every other feature ([UserTokenProvider]): only while the
/// stored one is that user's.
class AuthRepositoryImpl implements AuthRepository, UserTokenProvider {
  AuthRepositoryImpl({
    required AuthRemoteDataSource remoteDataSource,
    required UserTokenStorage tokenStorage,
  }) : _remoteDataSource = remoteDataSource,
       _tokenStorage = tokenStorage;

  final AuthRemoteDataSource _remoteDataSource;
  final UserTokenStorage _tokenStorage;

  /// The user of the session this tab shows. In memory: each tab has its own.
  String? _userId;

  /// The tokens the backend refused since the session began.
  final Set<String> _rejectedTokens = {};

  @override
  Future<Result<UserSession>> logIn({
    required String email,
    required String password,
  }) async {
    try {
      return Success(
        await _remoteDataSource.logIn(email: email, password: password),
      );
    } on ApiException catch (exception) {
      return Failed(_mapLoginException(exception));
    }
  }

  @override
  Future<void> keepSession(UserSession session) {
    _userId = session.user.id;
    _rejectedTokens.clear();
    return _tokenStorage.save(
      StoredUserToken(token: session.token, userId: session.user.id),
    );
  }

  @override
  Future<StoredSessionOwner> storedSessionOwner() async {
    final stored = await _tokenStorage.read();
    if (stored == null) return StoredSessionOwner.nobody;
    return stored.userId == _userId
        ? StoredSessionOwner.thisUser
        : StoredSessionOwner.anotherUser;
  }

  @override
  Stream<void> get storedSessionChanges => _tokenStorage.externalChanges;

  @override
  Future<Result<UserSession>> checkStatus() async {
    final asked = await _tokenStorage.read();
    if (asked == null) return const Failed(AuthFailure());
    final userId = _userId;

    try {
      final session = await _remoteDataSource.checkStatus(token: asked.token);
      final stored = await _tokenStorage.read();
      // This tab signed out, or in as somebody else, while the request
      // travelled: the answer is about a session that is gone.
      if (_userId != userId) return const Failed(AuthFailure());
      if (stored?.token == asked.token) {
        // check-status answers with a freshly signed token; the stored one is
        // replaced so the 2h lifetime restarts on every app start.
        await keepSession(session);
      } else if (stored?.userId == session.user.id) {
        // Another tab renewed it, or the same person signed in again: that
        // token is newer than anything this answer is about.
        _userId = session.user.id;
      } else {
        return const Failed(AuthFailure());
      }
      return Success(session);
    } on ApiException catch (exception) {
      // The shared status code mapping is exactly the "Common errors" table of
      // the contract.
      final failure = failureFromApiException(exception);
      if (failure is AuthFailure) {
        tokenRejected(asked.token);
        // A rejected token is useless: drop it — the very token that was
        // rejected, never one stored after the request left. A network failure
        // says nothing about the token, so it is kept and the user can retry.
        if ((await _tokenStorage.read())?.token == asked.token) {
          await _tokenStorage.clear();
        }
      }
      return Failed(failure);
    }
  }

  @override
  Future<void> logOut() => _end(drops: (_) => true);

  @override
  Future<void> dropRejectedSession() => _end(
    drops: (token) =>
        // Ended for a reason no token was reported for: it is the session's own.
        _rejectedTokens.isEmpty || _rejectedTokens.contains(token),
  );

  Future<void> _end({required bool Function(String token) drops}) async {
    final userId = _userId;
    // First of all: from here on nothing goes out in this user's name.
    _userId = null;
    final stored = await _tokenStorage.read();
    if (stored == null || stored.userId != userId) return;
    if (drops(stored.token)) await _tokenStorage.clear();
  }

  @override
  Future<String?> currentToken() async {
    final stored = await _tokenStorage.read();
    return stored != null && stored.userId == _userId ? stored.token : null;
  }

  @override
  void tokenRejected(String token) => _rejectedTokens.add(token);

  Failure _mapLoginException(ApiException exception) => switch (exception) {
    NetworkApiException() => const NetworkFailure(),
    MalformedResponseApiException() => const UnexpectedFailure(
      'La respuesta del servidor no pudo interpretarse.',
    ),
    HttpApiException(:final statusCode) => switch (statusCode) {
      400 => const ValidationFailure('Email o contraseña no válidos.'),
      401 => const AuthFailure('Email o contraseña incorrectos.'),
      403 => const ForbiddenFailure(),
      404 => const NotFoundFailure(),
      409 => const ConflictFailure(),
      _ => const ServerFailure(),
    },
  };
}
