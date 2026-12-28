import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/device_applications/domain/entities/device_application_inventory.dart';
import 'package:remote_control_web/features/device_applications/domain/repositories/device_applications_repository.dart';

/// Scripted [DeviceApplicationsRepository]: every device answers [inventory],
/// unless [inventories] has one of its own.
class FakeDeviceApplicationsRepository implements DeviceApplicationsRepository {
  DeviceApplicationInventory inventory =
      const DeviceApplicationInventory.neverReported();
  final Map<String, DeviceApplicationInventory> inventories = {};
  Failure? failure;

  /// Keeps a read in flight. Read when the call starts.
  Future<void>? gate;

  final List<String> requestedIds = [];

  @override
  Future<Result<DeviceApplicationInventory>> loadInventory({
    required String deviceId,
  }) async {
    requestedIds.add(deviceId);
    final answer = inventories[deviceId] ?? inventory;
    final wait = gate;
    if (wait != null) await wait;
    final current = failure;
    return current != null ? Failed(current) : Success(answer);
  }
}

/// 23/12/2026 12:04 in UTC-3.
final DateTime inventoryReportedAt = DateTime.utc(2026, 12, 23, 15, 4, 12);

/// Two installed, one looked for and not found, one nobody looked for.
DeviceApplicationInventory buildInventory({
  DateTime? reportedAt,
  List<DeviceApplication>? applications,
}) => DeviceApplicationInventory(
  reportedAt: reportedAt ?? inventoryReportedAt,
  applications:
      applications ??
      const [
        DeviceApplication(name: 'H1', state: DeviceApplicationState.unknown),
        DeviceApplication(
          name: 'Jaguar',
          state: DeviceApplicationState.notDetected,
        ),
        DeviceApplication(
          name: 'Jaguar BT',
          state: DeviceApplicationState.installed,
          versionName: '3.4.1',
          versionCode: '18',
        ),
        DeviceApplication(
          name: 'ST Remoto',
          state: DeviceApplicationState.installed,
        ),
      ],
);
