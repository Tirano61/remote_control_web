import '../../../../core/network/api_client.dart';
import '../../domain/entities/device_application_inventory.dart';
import '../models/device_application_inventory_dto.dart';

/// REST access to `GET /devices/:id/applications`, as documented in
/// `docs/backend/ENDPOINTS.md`. It takes a User JWT with role `admin` or
/// `tecnico`, no body and no query parameters.
abstract interface class DeviceApplicationsRemoteDataSource {
  Future<DeviceApplicationInventory> fetchInventory({
    required String deviceId,
    required String token,
  });
}

class DeviceApplicationsRemoteDataSourceImpl
    implements DeviceApplicationsRemoteDataSource {
  const DeviceApplicationsRemoteDataSourceImpl({required ApiClient apiClient})
    : _apiClient = apiClient;

  static String applicationsPath(String deviceId) =>
      '/devices/$deviceId/applications';

  final ApiClient _apiClient;

  @override
  Future<DeviceApplicationInventory> fetchInventory({
    required String deviceId,
    required String token,
  }) async {
    final response = await _apiClient.get(
      applicationsPath(deviceId),
      bearerToken: token,
    );
    return DeviceApplicationInventoryDto.fromJson(response.data);
  }
}
