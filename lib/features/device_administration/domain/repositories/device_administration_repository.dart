import '../../../../core/error/result.dart';
import '../../../devices/domain/entities/device.dart';
import '../entities/device_field.dart';
import '../entities/enrollment_code.dart';

/// The administrative operations on devices.
///
/// Apart from `DeviceRepository`, which only reads: the technician console
/// needs no write access, and only an administrator's console builds anything
/// on top of this one.
///
/// What it returns is the answer to one operation, not the state of the fleet:
/// that is still `GET /devices`, read again after each change.
abstract interface class DeviceAdministrationRepository {
  /// `POST /devices`. The backend assigns `id` and `publicId`.
  Future<Result<Device>> createDevice(DeviceFieldValues fields);

  /// `PATCH /devices/:id` with the descriptive fields of [changes] only.
  Future<Result<Device>> updateDevice({
    required String id,
    required DeviceFieldValues changes,
  });

  /// `PATCH /devices/:id` with `isActive` only. Disabling is a revocation,
  /// complete when the backend answers.
  Future<Result<Device>> setDeviceEnabled({
    required String id,
    required bool enabled,
  });

  /// `POST /devices/:id/enrollment`. Revokes every pending code of the device.
  Future<Result<EnrollmentCode>> issueEnrollmentCode({
    required String deviceId,
  });

  /// `DELETE /devices/:id`. A logical deletion and a revocation, complete when
  /// the backend answers: the device cannot be restored, enabled nor enrolled
  /// again, and its history is kept. Refused while it has a live assistance.
  Future<Result<void>> deleteDevice({required String id});
}
