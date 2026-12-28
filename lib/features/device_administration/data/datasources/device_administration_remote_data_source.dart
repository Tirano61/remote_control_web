import '../../../../core/network/api_client.dart';
import '../../../devices/data/models/device_dto.dart';
import '../../../devices/domain/entities/device.dart';
import '../../domain/entities/device_field.dart';
import '../../domain/entities/enrollment_code.dart';
import '../models/enrollment_code_dto.dart';

/// The writes of "Devices administration — Web" (`docs/backend/ENDPOINTS.md`).
///
/// The validation pipe of the backend refuses a body with any property it does
/// not know, so nothing but the documented ones is ever sent.
abstract interface class DeviceAdministrationRemoteDataSource {
  /// `POST /devices` — answers `201` with the device.
  Future<Device> createDevice({
    required DeviceFieldValues fields,
    required String token,
  });

  /// `PATCH /devices/:id` with descriptive fields.
  Future<Device> updateDevice({
    required String id,
    required DeviceFieldValues changes,
    required String token,
  });

  /// `PATCH /devices/:id` with `isActive` alone.
  Future<Device> setDeviceActive({
    required String id,
    required bool isActive,
    required String token,
  });

  /// `POST /devices/:id/enrollment` — no body, answers `201` with the code.
  Future<EnrollmentCode> createEnrollment({
    required String deviceId,
    required String token,
  });

  /// `DELETE /devices/:id` — no body, answers `204` with none.
  Future<void> deleteDevice({required String id, required String token});
}

class DeviceAdministrationRemoteDataSourceImpl
    implements DeviceAdministrationRemoteDataSource {
  const DeviceAdministrationRemoteDataSourceImpl({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String devicesPath = '/devices';

  static String devicePath(String id) => '$devicesPath/$id';

  static String enrollmentPath(String id) => '$devicesPath/$id/enrollment';

  final ApiClient _apiClient;

  @override
  Future<Device> createDevice({
    required DeviceFieldValues fields,
    required String token,
  }) async {
    final response = await _apiClient.post(
      devicesPath,
      body: _toJson(fields),
      bearerToken: token,
    );
    return DeviceDto.fromJson(response.data);
  }

  @override
  Future<Device> updateDevice({
    required String id,
    required DeviceFieldValues changes,
    required String token,
  }) => _patch(id, _toJson(changes), token);

  @override
  Future<Device> setDeviceActive({
    required String id,
    required bool isActive,
    required String token,
  }) => _patch(id, {'isActive': isActive}, token);

  @override
  Future<EnrollmentCode> createEnrollment({
    required String deviceId,
    required String token,
  }) async {
    final response = await _apiClient.post(
      enrollmentPath(deviceId),
      bearerToken: token,
    );
    return EnrollmentCodeDto.fromJson(response.data, deviceId: deviceId);
  }

  @override
  Future<void> deleteDevice({required String id, required String token}) async {
    // A `204` has no body, and nothing of a body would be read: the device is
    // gone, and the list is read again to show it.
    await _apiClient.delete(devicePath(id), bearerToken: token);
  }

  Future<Device> _patch(
    String id,
    Map<String, dynamic> body,
    String token,
  ) async {
    final response = await _apiClient.patch(
      devicePath(id),
      body: body,
      bearerToken: token,
    );
    return DeviceDto.fromJson(response.data);
  }

  static Map<String, dynamic> _toJson(DeviceFieldValues fields) => {
    for (final MapEntry(:key, :value) in fields.entries)
      switch (key) {
        DeviceField.deviceName => 'name',
        DeviceField.alias => 'alias',
        DeviceField.manufacturer => 'manufacturer',
        DeviceField.model => 'model',
        DeviceField.androidVersion => 'androidVersion',
        DeviceField.appVersion => 'appVersion',
      }: value.isEmpty && key.isRemovable
          ? null
          : value,
  };
}
