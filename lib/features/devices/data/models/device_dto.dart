import '../../../../core/network/api_exception.dart';
import '../../domain/entities/device.dart';
import 'device_alias_json.dart';
import 'device_diagnostics_dto.dart';

/// Maps the device payload of `remote_control_backend` into [Device].
///
/// The same object shape is returned by `POST /devices`, `GET /devices`,
/// `GET /devices/:id` and `PATCH /devices/:id`.
class DeviceDto {
  const DeviceDto._();

  /// Throws [MalformedResponseApiException] when a required field is missing
  /// or has an unexpected type.
  static Device fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final publicId = json['publicId'];
    final isActive = json['isActive'];
    final isOnline = json['isOnline'];

    if (id is! String ||
        publicId is! String ||
        isActive is! bool ||
        isOnline is! bool) {
      throw const MalformedResponseApiException();
    }

    return Device(
      id: id,
      publicId: publicId,
      isActive: isActive,
      isOnline: isOnline,
      name: _optionalString(json['name']),
      alias: deviceAliasFromJson(json['alias']),
      manufacturer: _optionalString(json['manufacturer']),
      model: _optionalString(json['model']),
      androidVersion: _optionalString(json['androidVersion']),
      appVersion: _optionalString(json['appVersion']),
      createdAt: _optionalDate(json['createdAt']),
      updatedAt: _optionalDate(json['updatedAt']),
      // BACKEND Prompt 40. Optional on purpose: a backend that predates them
      // omits both, and the device is still listed.
      lastConnectedAt: _optionalDate(json['lastConnectedAt']),
      lastDisconnectedAt: _optionalDate(json['lastDisconnectedAt']),
      // BACKEND Prompt 41. Optional too: absent, `null` or malformed is no
      // diagnostics, and the device is still listed.
      diagnostics: DeviceDiagnosticsDto.fromJson(json['diagnostics']),
    );
  }

  static List<Device> listFromJson(List<Map<String, dynamic>> json) =>
      json.map(fromJson).toList(growable: false);

  static String? _optionalString(dynamic value) =>
      value is String ? value : null;

  /// An ISO 8601 date, or `null` when it is absent, `null` or unreadable.
  ///
  /// Dates are descriptive: a bad one is shown as unknown rather than making
  /// the whole device list unreadable. The instant is kept as sent (UTC);
  /// converting it to local time is the presentation's job.
  static DateTime? _optionalDate(dynamic value) =>
      value is String ? DateTime.tryParse(value) : null;
}
