import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/enrollment_code.dart';
import 'package:remote_control_web/features/device_administration/domain/failures/device_administration_failures.dart';
import 'package:remote_control_web/features/device_administration/domain/repositories/device_administration_repository.dart';
import 'package:remote_control_web/features/devices/domain/entities/device.dart';

import 'console_test_doubles.dart';

/// Made up: no real device nor code.
const String createdDeviceId = '770e8400-e29b-41d4-a716-446655440077';
const String createdPublicId = '780-724-863';
const String secretCode = '482719';

/// Scripted [DeviceAdministrationRepository].
///
/// Like the backend, a change that succeeds is what the next `GET /devices`
/// answers: give it the [FakeDeviceRepository] the console reads from.
class FakeDeviceAdministrationRepository
    implements DeviceAdministrationRepository {
  FakeDeviceAdministrationRepository([this.devices]);

  final FakeDeviceRepository? devices;

  /// Answered instead of doing anything, until it is set back to `null`.
  Failure? failure;

  /// Keeps the operation in flight. The change is applied when it completes.
  Future<void>? gate;

  /// An edit or a deletion is applied, but [failure] is answered all the same:
  /// the answer was lost, or said that the revocation was left incomplete.
  bool isAnswerLost = false;

  final List<DeviceFieldValues> created = [];
  final List<({String id, DeviceFieldValues changes})> updated = [];
  final List<({String id, bool enabled})> accessChanges = [];
  final List<String> codesIssuedFor = [];
  final List<String> deletions = [];

  /// What the next code says. The lifetime counts from the call.
  String code = secretCode;
  Duration codeLifetime = const Duration(minutes: 30);

  int get callCount =>
      created.length +
      updated.length +
      accessChanges.length +
      codesIssuedFor.length +
      deletions.length;

  @override
  Future<Result<Device>> createDevice(DeviceFieldValues fields) {
    created.add(fields);
    return _answer(() {
      final device = buildDevice(
        id: createdDeviceId,
        publicId: createdPublicId,
        name: fields[DeviceField.deviceName],
        alias: fields[DeviceField.alias],
        manufacturer: fields[DeviceField.manufacturer],
        model: fields[DeviceField.model],
        androidVersion: fields[DeviceField.androidVersion],
        appVersion: fields[DeviceField.appVersion],
        isOnline: false,
      );
      final source = devices;
      if (source != null) source.devices = [device, ...source.devices];
      return device;
    });
  }

  @override
  Future<Result<Device>> updateDevice({
    required String id,
    required DeviceFieldValues changes,
  }) {
    updated.add((id: id, changes: changes));
    return _answer(
      () => _replace(id, (device) => _copy(device, changes: changes)),
    );
  }

  @override
  Future<Result<Device>> setDeviceEnabled({
    required String id,
    required bool enabled,
  }) {
    accessChanges.add((id: id, enabled: enabled));
    return _answer(
      () => _replace(id, (device) => _copy(device, isActive: enabled)),
    );
  }

  @override
  Future<Result<EnrollmentCode>> issueEnrollmentCode({
    required String deviceId,
  }) {
    codesIssuedFor.add(deviceId);
    return _answer(
      () => EnrollmentCode(
        deviceId: deviceId,
        publicId: _find(deviceId).publicId,
        value: code,
        expiresAt: DateTime.now().toUtc().add(codeLifetime),
      ),
    );
  }

  /// Like the backend: a logical deletion, after which the device is never
  /// listed again, and `404 DEVICE_NOT_FOUND` to any later one.
  @override
  Future<Result<void>> deleteDevice({required String id}) async {
    deletions.add(id);
    final current = failure;
    final pending = gate;
    if (pending != null) await pending;
    if (current != null && !isAnswerLost) return Failed(current);
    final source = devices;
    final exists = source?.devices.any((device) => device.id == id) ?? true;
    if (current == null && !exists) return const Failed(kDeviceAlreadyDeleted);
    if (source != null) {
      source.devices = [
        for (final device in source.devices)
          if (device.id != id) device,
      ];
    }
    return current == null ? const Success<void>(null) : Failed(current);
  }

  Future<Result<T>> _answer<T>(T Function() apply) async {
    final current = failure;
    final pending = gate;
    if (pending != null) await pending;
    if (current != null && !isAnswerLost) return Failed(current);
    final answer = apply();
    return current == null ? Success(answer) : Failed(current);
  }

  Device _find(String id) => (devices?.devices ?? const <Device>[]).firstWhere(
    (device) => device.id == id,
    orElse: () => buildDevice(id: id),
  );

  Device _replace(String id, Device Function(Device device) change) {
    final changed = change(_find(id));
    final source = devices;
    if (source != null) {
      source.devices = [
        for (final device in source.devices) device.id == id ? changed : device,
      ];
    }
    return changed;
  }

  /// A device that is no longer active has no live connection either.
  static Device _copy(
    Device device, {
    DeviceFieldValues changes = const {},
    bool? isActive,
  }) => Device(
    id: device.id,
    publicId: device.publicId,
    isActive: isActive ?? device.isActive,
    isOnline: (isActive ?? device.isActive) && device.isOnline,
    name: changes[DeviceField.deviceName] ?? device.name,
    alias: switch (changes[DeviceField.alias]) {
      null => device.alias,
      '' => null,
      final alias => alias,
    },
    manufacturer: changes[DeviceField.manufacturer] ?? device.manufacturer,
    model: changes[DeviceField.model] ?? device.model,
    androidVersion:
        changes[DeviceField.androidVersion] ?? device.androidVersion,
    appVersion: changes[DeviceField.appVersion] ?? device.appVersion,
    createdAt: device.createdAt,
    updatedAt: device.updatedAt,
    lastConnectedAt: device.lastConnectedAt,
    lastDisconnectedAt: device.lastDisconnectedAt,
    diagnostics: device.diagnostics,
  );
}
