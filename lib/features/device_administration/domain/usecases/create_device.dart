import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../devices/domain/entities/device.dart';
import '../entities/device_field.dart';
import '../repositories/device_administration_repository.dart';

/// Registers a device. Every field is optional; blanks are not sent.
class CreateDevice {
  const CreateDevice({required DeviceAdministrationRepository repository})
    : _repository = repository;

  final DeviceAdministrationRepository _repository;

  Future<Result<Device>> call(DeviceFieldValues typed) async {
    for (final MapEntry(:key, :value) in typed.entries) {
      final error = key.validate(value);
      if (error != null) {
        return Failed(ValidationFailure('${key.label}: $error'));
      }
    }
    return _repository.createDevice(normalizedDeviceFields(typed));
  }
}
