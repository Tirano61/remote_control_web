import '../../../../core/error/result.dart';
import '../entities/enrollment_code.dart';
import '../repositories/device_administration_repository.dart';

/// Asks the backend for an activation code: the first one of a device, or the
/// one that will re-enroll it. The contract has a single endpoint for both.
///
/// Issuing a code revokes the pending ones and nothing else. A device that was
/// already activated keeps its credential, its connection and its assistance
/// until a tablet *uses* the new code.
class IssueEnrollmentCode {
  const IssueEnrollmentCode({
    required DeviceAdministrationRepository repository,
  }) : _repository = repository;

  final DeviceAdministrationRepository _repository;

  Future<Result<EnrollmentCode>> call({required String deviceId}) =>
      _repository.issueEnrollmentCode(deviceId: deviceId);
}
