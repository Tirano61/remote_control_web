import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';
import 'package:remote_control_web/features/device_administration/domain/services/device_enrollment_evidence.dart';
import 'package:remote_control_web/features/device_administration/domain/usecases/create_device.dart';
import 'package:remote_control_web/features/device_administration/domain/usecases/update_device.dart';
import 'package:remote_control_web/features/devices/domain/entities/device.dart';
import 'package:remote_control_web/features/devices/domain/entities/device_diagnostics.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/device_administration_test_doubles.dart';

void main() {
  group('validation follows the contract', () {
    const limits = {
      DeviceField.deviceName: 100,
      DeviceField.manufacturer: 100,
      DeviceField.model: 100,
      DeviceField.androidVersion: 50,
      DeviceField.appVersion: 50,
    };

    test('there are exactly the five documented fields', () {
      expect(DeviceField.values.toSet(), limits.keys.toSet());
    });

    for (final MapEntry(key: field, value: limit) in limits.entries) {
      test('${field.name} takes up to $limit characters', () {
        expect(field.validate('a' * limit), isNull);
        expect(field.validate('a' * (limit + 1)), contains('$limit'));
        // Spaces around are not sent, so they do not count.
        expect(field.validate('  ${'a' * limit}  '), isNull);
      });
    }

    test('characters are counted as the backend does, not UTF-16 units', () {
      expect(DeviceField.androidVersion.validate('😀' * 50), isNull);
      expect(DeviceField.androidVersion.validate('😀' * 51), isNotNull);
    });

    test('empty is fine while there is nothing to lose', () {
      expect(DeviceField.deviceName.validate('   '), isNull);
      expect(DeviceField.deviceName.validate('', stored: ' '), isNull);
      expect(DeviceField.deviceName.validate('', stored: 'Tolva'), isNotNull);
    });
  });

  group('CreateDevice', () {
    test('trims, and leaves blanks out', () async {
      final repository = FakeDeviceAdministrationRepository();

      final result = await CreateDevice(repository: repository)({
        DeviceField.deviceName: '  Tolva 01 ',
        DeviceField.model: '   ',
      });

      expect(result, isA<Success<Device>>());
      expect(repository.created, [
        {DeviceField.deviceName: 'Tolva 01'},
      ]);
    });

    test('an invalid field makes no request', () async {
      final repository = FakeDeviceAdministrationRepository();

      final result = await CreateDevice(repository: repository)({
        DeviceField.appVersion: 'v' * 51,
      });

      expect((result as Failed<Device>).failure, isA<ValidationFailure>());
      expect(repository.callCount, 0);
    });
  });

  group('UpdateDevice', () {
    final device = buildDevice(name: 'Tolva', model: 'SM-X210');
    DeviceFieldValues typed({String name = 'Tolva', String? model}) => {
      for (final field in DeviceField.values) field: field.of(device) ?? '',
      DeviceField.deviceName: name,
      DeviceField.model: ?model,
    };

    test('sends only what changed', () async {
      final repository = FakeDeviceAdministrationRepository();

      await UpdateDevice(repository: repository)(
        device,
        typed(name: ' Tolva 2 '),
      );

      expect(repository.updated.single.id, device.id);
      expect(repository.updated.single.changes, {
        DeviceField.deviceName: 'Tolva 2',
      });
    });

    test('nothing changed, or a value emptied, makes no request', () async {
      final repository = FakeDeviceAdministrationRepository();
      final update = UpdateDevice(repository: repository);

      for (final values in [typed(), typed(name: ' Tolva '), typed(name: '')]) {
        final result = await update(device, values);
        expect((result as Failed<Device>).failure, isA<ValidationFailure>());
      }
      expect(repository.callCount, 0);
    });
  });

  test('what shows that a device was activated before', () {
    final at = DateTime.utc(2026, 3, 11);
    expect(buildDevice(isOnline: false).wasSeenActivated, isFalse);
    expect(buildDevice().wasSeenActivated, isTrue);
    expect(
      buildDevice(isOnline: false, lastConnectedAt: at).wasSeenActivated,
      isTrue,
    );
    expect(
      buildDevice(isOnline: false, lastDisconnectedAt: at).wasSeenActivated,
      isTrue,
    );
    expect(
      buildDevice(
        isOnline: false,
        diagnostics: const DeviceDiagnostics(batteryLevel: 50),
      ).wasSeenActivated,
      isTrue,
    );
  });
}
