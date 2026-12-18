import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../devices/domain/entities/device.dart';
import '../entities/device_field.dart';
import '../repositories/device_administration_repository.dart';

/// Edits the descriptive fields of a device, sending only what changed.
///
/// It can never enable, disable nor enroll: those are other operations.
class UpdateDevice {
  const UpdateDevice({required DeviceAdministrationRepository repository})
    : _repository = repository;

  final DeviceAdministrationRepository _repository;

  Future<Result<Device>> call(Device device, DeviceFieldValues typed) async {
    for (final MapEntry(:key, :value) in typed.entries) {
      final error = key.validate(value, stored: key.of(device));
      if (error != null) {
        return Failed(ValidationFailure('${key.label}: $error'));
      }
    }
    final changes = changedDeviceFields(device, typed);
    if (changes.isEmpty) {
      return const Failed(ValidationFailure('No hay cambios para guardar.'));
    }
    return _repository.updateDevice(id: device.id, changes: changes);
  }
}
