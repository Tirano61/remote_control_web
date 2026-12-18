import '../../../../core/error/result.dart';
import '../../../devices/domain/entities/device.dart';
import '../repositories/device_administration_repository.dart';

/// Enables or disables a device.
///
/// Disabling is a revocation the **backend** carries out: it ends the live
/// assistance (`SYSTEM`), cuts the tablet's connections and refuses its
/// credential. Nothing of that is done, or undone, from here.
class SetDeviceEnabled {
  const SetDeviceEnabled({required DeviceAdministrationRepository repository})
    : _repository = repository;

  final DeviceAdministrationRepository _repository;

  Future<Result<Device>> call(Device device, {required bool enabled}) =>
      _repository.setDeviceEnabled(id: device.id, enabled: enabled);
}
