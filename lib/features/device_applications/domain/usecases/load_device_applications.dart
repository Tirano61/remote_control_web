import '../../../../core/error/result.dart';
import '../entities/device_application_inventory.dart';
import '../repositories/device_applications_repository.dart';

/// Reads the last inventory the backend received from a device.
class LoadDeviceApplications {
  const LoadDeviceApplications({
    required DeviceApplicationsRepository repository,
  }) : _repository = repository;

  final DeviceApplicationsRepository _repository;

  Future<Result<DeviceApplicationInventory>> call(String deviceId) =>
      _repository.loadInventory(deviceId: deviceId);
}
