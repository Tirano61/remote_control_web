import '../../../../core/auth/user_token_provider.dart';
import '../../../../core/error/api_failure_mapper.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../../core/network/api_exception.dart';
import '../../domain/entities/device_application_inventory.dart';
import '../../domain/repositories/device_applications_repository.dart';
import '../datasources/device_applications_remote_data_source.dart';

class DeviceApplicationsRepositoryImpl implements DeviceApplicationsRepository {
  const DeviceApplicationsRepositoryImpl({
    required DeviceApplicationsRemoteDataSource remoteDataSource,
    required UserTokenProvider tokenProvider,
  }) : _remoteDataSource = remoteDataSource,
       _tokenProvider = tokenProvider;

  final DeviceApplicationsRemoteDataSource _remoteDataSource;
  final UserTokenProvider _tokenProvider;

  /// No token at all is treated like a rejected one: the session is over.
  @override
  Future<Result<DeviceApplicationInventory>> loadInventory({
    required String deviceId,
  }) async {
    final token = await _tokenProvider.currentToken();
    if (token == null || token.isEmpty) return const Failed(AuthFailure());

    try {
      return Success(
        await _remoteDataSource.fetchInventory(
          deviceId: deviceId,
          token: token,
        ),
      );
    } on ApiException catch (exception) {
      return Failed(
        failureFromApiException(
          exception,
          overrides: (statusCode) => switch (statusCode) {
            403 => const ForbiddenFailure(
              'No tienes permisos para consultar las aplicaciones del '
              'dispositivo.',
            ),
            404 => const NotFoundFailure(
              'El dispositivo no existe o fue eliminado.',
            ),
            _ => null,
          },
        ),
      );
    }
  }
}
