import '../../../../core/error/result.dart';
import '../entities/device_application_inventory.dart';

/// Reads the application inventory of a device. The console never writes it:
/// only the tablet reports one.
abstract interface class DeviceApplicationsRepository {
  /// `GET /devices/:id/applications` — [deviceId] is the internal UUID.
  Future<Result<DeviceApplicationInventory>> loadInventory({
    required String deviceId,
  });
}
