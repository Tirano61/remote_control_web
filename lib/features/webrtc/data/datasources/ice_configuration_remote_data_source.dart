import '../../../../core/network/api_client.dart';
import '../../domain/entities/issued_ice_configuration.dart';
import '../models/ice_configuration_dto.dart';

/// REST access to `GET /remote-sessions/:id/ice-config`.
///
/// The technician's route, with the User JWT. The `/device/...` one needs a
/// Device JWT, which this application must never hold.
abstract interface class IceConfigurationRemoteDataSource {
  Future<IssuedIceConfiguration> fetch({
    required String remoteSessionId,
    required String token,
    required Future<void> cancelled,
  });
}

class IceConfigurationRemoteDataSourceImpl
    implements IceConfigurationRemoteDataSource {
  const IceConfigurationRemoteDataSourceImpl({required ApiClient apiClient})
    : _apiClient = apiClient;

  static String iceConfigPath(String remoteSessionId) =>
      '/remote-sessions/$remoteSessionId/ice-config';

  final ApiClient _apiClient;

  @override
  Future<IssuedIceConfiguration> fetch({
    required String remoteSessionId,
    required String token,
    required Future<void> cancelled,
  }) async {
    // Nothing but the token says who asks: no technicianId, no body and no
    // query. The backend derives the participant.
    final response = await _apiClient.get(
      iceConfigPath(remoteSessionId),
      bearerToken: token,
      cancelled: cancelled,
    );
    return IceConfigurationDto.fromJson(
      response.data,
      remoteSessionId: remoteSessionId,
    );
  }
}
