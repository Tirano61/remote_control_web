import '../../../../core/error/result.dart';
import '../../../devices/domain/entities/device.dart';
import '../../../devices/domain/repositories/device_repository.dart';

/// Whether `GET /devices` still lists [Device]: after a deletion whose answer
/// was lost, the only way to know whether it was applied. A deleted device is
/// never listed again; one that is still listed was not deleted.
class IsDeviceListed {
  const IsDeviceListed({required DeviceRepository repository})
    : _repository = repository;

  final DeviceRepository _repository;

  Future<Result<bool>> call(Device device) async =>
      switch (await _repository.loadDevices()) {
        Success(value: final devices) => Success(
          devices.any((listed) => listed.id == device.id),
        ),
        Failed(:final failure) => Failed(failure),
      };
}
