import '../../../../core/error/result.dart';
import '../../../devices/domain/entities/device.dart';
import '../repositories/device_administration_repository.dart';

/// Deletes a device for good.
///
/// A revocation the **backend** carries out before it answers: the tablet is
/// disconnected and its credential and codes refused, its open support requests
/// are cancelled, and the device leaves every list but the history. It refuses
/// a device with a live assistance. Nothing of that is done, or undone, from
/// here.
class DeleteDevice {
  const DeleteDevice({required DeviceAdministrationRepository repository})
    : _repository = repository;

  final DeviceAdministrationRepository _repository;

  Future<Result<void>> call(Device device) =>
      _repository.deleteDevice(id: device.id);
}
