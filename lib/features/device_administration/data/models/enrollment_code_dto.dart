import '../../../../core/network/api_exception.dart';
import '../../domain/entities/enrollment_code.dart';

/// Maps the answer of `POST /devices/:id/enrollment`.
class EnrollmentCodeDto {
  const EnrollmentCodeDto._();

  static final RegExp _sixDigits = RegExp(r'^\d{6}$');

  /// Throws [MalformedResponseApiException] when anything is missing, is not of
  /// the documented shape, or belongs to a device other than [deviceId]: a code
  /// that may not work is not worth dictating. The exception names the field,
  /// never its value.
  static EnrollmentCode fromJson(
    Map<String, dynamic> json, {
    required String deviceId,
  }) {
    if (json['deviceId'] != deviceId) {
      throw const MalformedResponseApiException('deviceId');
    }
    final publicId = json['publicId'];
    if (publicId is! String || publicId.isEmpty) {
      throw const MalformedResponseApiException('publicId');
    }
    final code = json['enrollmentCode'];
    if (code is! String || !_sixDigits.hasMatch(code)) {
      throw const MalformedResponseApiException('enrollmentCode');
    }
    final rawExpiresAt = json['expiresAt'];
    final expiresAt = rawExpiresAt is String
        ? DateTime.tryParse(rawExpiresAt)
        : null;
    if (expiresAt == null) {
      throw const MalformedResponseApiException('expiresAt');
    }
    return EnrollmentCode(
      deviceId: deviceId,
      publicId: publicId,
      value: code,
      expiresAt: expiresAt,
    );
  }
}
