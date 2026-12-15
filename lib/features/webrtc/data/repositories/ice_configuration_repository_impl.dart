import '../../../../core/auth/user_token_provider.dart';
import '../../../../core/logging/debug_log.dart';
import '../../../../core/network/api_exception.dart';
import '../../domain/entities/ice_configuration_answer.dart';
import '../../domain/repositories/ice_configuration_repository.dart';
import '../datasources/ice_configuration_remote_data_source.dart';

/// Asks with the current User JWT, and turns what comes back into the few
/// reactions a negotiation knows.
///
/// A `401` is not retried here: there is no refresh token, so the same request
/// would be refused again. Whether the session of the user is really over is
/// `GET /auth/check-status`'s to say, and the console's to ask.
class IceConfigurationRepositoryImpl implements IceConfigurationRepository {
  const IceConfigurationRepositoryImpl({
    required IceConfigurationRemoteDataSource remoteDataSource,
    required UserTokenProvider tokenProvider,
  }) : _remoteDataSource = remoteDataSource,
       _tokenProvider = tokenProvider;

  final IceConfigurationRemoteDataSource _remoteDataSource;
  final UserTokenProvider _tokenProvider;

  @override
  Future<IceConfigurationAnswer> request(
    String remoteSessionId, {
    required Future<void> abandoned,
  }) async {
    try {
      final token = await _tokenProvider.currentToken();
      if (token == null || token.isEmpty) return _unauthorized;

      final issued = await _remoteDataSource.fetch(
        remoteSessionId: remoteSessionId,
        token: token,
        cancelled: abandoned,
      );

      // Signed out while it travelled, in another tab perhaps: the credentials
      // were issued to a user this browser no longer acts for.
      final current = await _tokenProvider.currentToken();
      if (current == null || current.isEmpty) return _unauthorized;
      return IceConfigurationIssued(issued);
    } on MalformedResponseApiException catch (exception) {
      // The name of the field, at most. Never the body.
      logDebug('ice configuration: $exception');
      return const IceConfigurationMalformed();
    } on ApiException catch (exception) {
      return _answerOf(exception);
    } catch (_) {
      // The token storage, at most. Nothing is printed, nothing is concluded.
      return const IceConfigurationUnavailable();
    }
  }

  static const IceConfigurationAnswer _unauthorized = IceConfigurationRefused(
    IceConfigurationRefusal.unauthorized,
  );

  static IceConfigurationAnswer _answerOf(
    ApiException exception,
  ) => switch (exception) {
    RateLimitedApiException(:final retryAfter) => IceConfigurationUnavailable(
      retryAfter: retryAfter,
    ),
    NetworkApiException() => const IceConfigurationUnavailable(),
    MalformedResponseApiException() => const IceConfigurationMalformed(),
    HttpApiException(:final statusCode) => switch (statusCode) {
      401 => _unauthorized,
      403 => const IceConfigurationRefused(IceConfigurationRefusal.forbidden),
      404 => const IceConfigurationRefused(IceConfigurationRefusal.notFound),
      409 => const IceConfigurationRefused(
        IceConfigurationRefusal.sessionClosed,
      ),
      // A timeout told by something in the middle, and a limit that does
      // not say until when.
      408 || 429 => const IceConfigurationUnavailable(),
      >= 400 && < 500 => const IceConfigurationRefused(
        IceConfigurationRefusal.rejected,
      ),
      _ => const IceConfigurationUnavailable(),
    },
  };
}
