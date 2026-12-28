import '../../../../core/network/api_exception.dart';
import '../../domain/entities/device_application_inventory.dart';

/// Maps the answer of `GET /devices/:id/applications`.
///
/// What decides the meaning of the answer — `status`, its date, the list and
/// the names — has to be there, or the whole answer is refused: guessing could
/// show a tablet that never reported as one without applications. Below that:
///
/// * a `state` this console does not know is [DeviceApplicationState.unknown],
///   never "not installed";
/// * a version that does not meet the contract is not known.
///
/// Nothing else is read. The contract carries no Android package id, and if one
/// ever came it would stay here.
class DeviceApplicationInventoryDto {
  const DeviceApplicationInventoryDto._();

  /// Longest `versionName` the backend accepts.
  static const int maxVersionNameLength = 64;

  /// Throws [MalformedResponseApiException].
  static DeviceApplicationInventory fromJson(Map<String, dynamic> json) {
    final applications = json['applications'];
    if (applications is! List) {
      throw const MalformedResponseApiException('applications');
    }
    switch (json['status']) {
      case 'NEVER_REPORTED':
        return const DeviceApplicationInventory.neverReported();
      case 'REPORTED':
        final value = json['reportedAt'];
        final reportedAt = value is String ? DateTime.tryParse(value) : null;
        if (reportedAt == null) {
          throw const MalformedResponseApiException('reportedAt');
        }
        return DeviceApplicationInventory(
          reportedAt: reportedAt,
          applications: List.unmodifiable(applications.map(_application)),
        );
      default:
        throw const MalformedResponseApiException('status');
    }
  }

  static DeviceApplication _application(Object? json) {
    if (json is! Map) throw const MalformedResponseApiException('applications');
    final name = json['name'];
    if (name is! String || name.trim().isEmpty) {
      throw const MalformedResponseApiException('applications.name');
    }
    final state = switch (json['state']) {
      'INSTALLED' => DeviceApplicationState.installed,
      'NOT_DETECTED' => DeviceApplicationState.notDetected,
      _ => DeviceApplicationState.unknown,
    };
    final isInstalled = state == DeviceApplicationState.installed;
    return DeviceApplication(
      name: name.trim(),
      state: state,
      versionName: isInstalled ? _versionName(json['versionName']) : null,
      versionCode: isInstalled ? _versionCode(json['versionCode']) : null,
    );
  }

  /// One line of printable text. Control and format characters are refused
  /// rather than shown: they could make a version read as another one.
  static String? _versionName(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    if (text.isEmpty || text.length > maxVersionNameLength) return null;
    return _unprintable.hasMatch(text) ? null : text;
  }

  static String? _versionCode(Object? value) =>
      value is String && _decimal.hasMatch(value) ? value : null;

  static final RegExp _unprintable = RegExp(
    r'[\p{C}\p{Zl}\p{Zp}]',
    unicode: true,
  );

  static final RegExp _decimal = RegExp(r'^[0-9]{1,19}$');
}
