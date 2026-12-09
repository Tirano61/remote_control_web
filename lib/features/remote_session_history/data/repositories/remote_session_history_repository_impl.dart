import '../../../../core/auth/user_token_provider.dart';
import '../../../../core/error/api_failure_mapper.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../../core/network/api_exception.dart';
import '../../domain/entities/remote_session_history_page.dart';
import '../../domain/entities/remote_session_history_request.dart';
import '../../domain/repositories/remote_session_history_repository.dart';
import '../datasources/remote_session_history_remote_data_source.dart';

/// Shown on a `403`: the account has no technician role, or asked for
/// another technician's history without being `admin`.
const String kHistoryForbiddenMessage =
    'No tienes permisos para consultar este historial de asistencias.';

/// Shown on a `400`. The console validates before sending, so this means the
/// filters and the backend disagree; the message does not pretend to know
/// which field.
const String kHistoryInvalidQueryMessage =
    'El servidor rechazó los filtros de la consulta. Revisa las fechas y '
    'vuelve a intentarlo.';

/// Implements the history on top of the REST data source.
///
/// The User JWT is read through [UserTokenProvider] and never leaves this
/// layer.
class RemoteSessionHistoryRepositoryImpl
    implements RemoteSessionHistoryRepository {
  const RemoteSessionHistoryRepositoryImpl({
    required RemoteSessionHistoryRemoteDataSource remoteDataSource,
    required UserTokenProvider tokenProvider,
  }) : _remoteDataSource = remoteDataSource,
       _tokenProvider = tokenProvider;

  final RemoteSessionHistoryRemoteDataSource _remoteDataSource;
  final UserTokenProvider _tokenProvider;

  @override
  Future<Result<RemoteSessionHistoryPage>> load(
    RemoteSessionHistoryRequest request,
  ) async {
    final token = await _tokenProvider.currentToken();
    if (token == null || token.isEmpty) return const Failed(AuthFailure());

    try {
      return Success(
        await _remoteDataSource.fetch(request: request, token: token),
      );
    } on ApiException catch (exception) {
      return Failed(
        failureFromApiException(
          exception,
          overrides: (statusCode) => switch (statusCode) {
            400 => const ValidationFailure(kHistoryInvalidQueryMessage),
            403 => const ForbiddenFailure(kHistoryForbiddenMessage),
            _ => null,
          },
        ),
      );
    }
  }
}
