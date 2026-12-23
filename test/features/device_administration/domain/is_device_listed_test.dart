import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/device_administration/domain/usecases/is_device_listed.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/device_administration_test_doubles.dart';

/// After a deletion whose answer was lost, `GET /devices` says what happened.
void main() {
  final device = buildDevice(id: createdDeviceId);
  late FakeDeviceRepository devices;
  late IsDeviceListed isListed;

  setUp(() {
    devices = FakeDeviceRepository();
    isListed = IsDeviceListed(repository: devices);
  });

  test('still listed: it was not deleted', () async {
    devices.devices = [buildDevice(), device];

    expect(await isListed(device), const Success(true));
    expect(devices.loadCount, 1);
  });

  test('not listed any more: it was deleted', () async {
    devices.devices = [buildDevice()];

    expect(await isListed(device), const Success(false));
  });

  test('it decides by the id, not by the name nor the public id', () async {
    devices.devices = [
      buildDevice(publicId: device.publicId, name: device.name),
    ];

    expect(await isListed(device), const Success(false));
  });

  test('the list cannot be read: not known, and why', () async {
    devices.failure = const NetworkFailure();

    expect(await isListed(device), const Failed<bool>(NetworkFailure()));
  });
}
