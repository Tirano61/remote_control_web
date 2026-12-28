import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';
import 'package:remote_control_web/features/device_administration/domain/usecases/create_device.dart';
import 'package:remote_control_web/features/device_administration/domain/usecases/set_device_enabled.dart';
import 'package:remote_control_web/features/device_administration/domain/usecases/update_device.dart';
import 'package:remote_control_web/features/device_administration/presentation/bloc/device_change/device_change_cubit.dart';
import 'package:remote_control_web/features/devices/domain/usecases/load_devices.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/device_administration_test_doubles.dart';

void main() {
  late FakeDeviceAdministrationRepository repository;
  late FakeDeviceRepository devices;
  late DeviceChangeCubit cubit;
  late int reloads;

  setUp(() {
    devices = FakeDeviceRepository();
    repository = FakeDeviceAdministrationRepository(devices);
    reloads = 0;
    cubit = DeviceChangeCubit(
      createDevice: CreateDevice(repository: repository),
      updateDevice: UpdateDevice(repository: repository),
      setDeviceEnabled: SetDeviceEnabled(repository: repository),
      loadDevices: LoadDevices(repository: devices),
      onDevicesChanged: () => reloads++,
    );
  });

  tearDown(() => cubit.close());

  const fields = {DeviceField.deviceName: 'Tolva'};

  test('a saved change reads the list again, once', () async {
    final states = <DeviceChangeState>[];
    final subscription = cubit.stream.listen(states.add);

    await cubit.create(fields);
    await pumpEventQueue();
    await subscription.cancel();

    expect(states, [isA<DeviceChangeSaving>(), isA<DeviceChangeSaved>()]);
    expect((cubit.state as DeviceChangeSaved).device.publicId, createdPublicId);
    expect(reloads, 1);
  });

  test('sent twice in a row, it is sent once', () async {
    final gate = Completer<void>();
    repository.gate = gate.future;

    final first = cubit.create(fields);
    await cubit.create(fields);
    await cubit.setEnabled(buildDevice(), enabled: false);
    expect(repository.callCount, 1);

    gate.complete();
    await first;
    // Nor once it is done: the dialog is about to close.
    await cubit.create(fields);
    expect(repository.callCount, 1);
    expect(reloads, 1);
  });

  group('an edit whose answer was lost', () {
    final device = buildDevice(name: 'Tolva', alias: 'Vieja');
    DeviceFieldValues typed(String alias) => {
      for (final field in DeviceField.values) field: field.of(device) ?? '',
      DeviceField.alias: alias,
    };

    setUp(() {
      devices.devices = [device];
      repository.failure = const NetworkFailure();
    });

    test('is read, never sent again', () async {
      repository.isAnswerLost = true;

      await cubit.edit(device, typed('Nueva'));

      final state = cubit.state as DeviceChangeFailed;
      expect(state.failure, isA<NetworkFailure>());
      expect((state.reading as DeviceReadingDone).device.alias, 'Nueva');
      expect(repository.updated, hasLength(1));
      expect(devices.loadCount, 1);
    });

    test('a read that fails can be asked for again', () async {
      devices.failure = const NetworkFailure();
      await cubit.edit(device, typed('Nueva'));
      expect(
        (cubit.state as DeviceChangeFailed).reading,
        isA<DeviceReadingFailed>(),
      );

      devices.failure = null;
      await cubit.readCurrent(device.id);

      final reading = (cubit.state as DeviceChangeFailed).reading;
      expect((reading as DeviceReadingDone).device.alias, 'Vieja');
      expect(repository.updated, hasLength(1));
    });

    test('the device may be gone from the list', () async {
      devices.devices = [];
      await cubit.edit(device, typed('Nueva'));
      expect(
        (cubit.state as DeviceChangeFailed).reading,
        isA<DeviceReadingNotListed>(),
      );
    });

    test('an answer that says no is not read again', () async {
      repository.failure = const ValidationFailure();
      await cubit.edit(device, typed('Nueva'));
      expect(
        (cubit.state as DeviceChangeFailed).reading,
        isA<DeviceReadingNotAsked>(),
      );
      expect(devices.loadCount, 0);
    });
  });

  test('a failed change can be sent again', () async {
    repository.failure = const ServerFailure();
    await cubit.setEnabled(buildDevice(), enabled: false);
    expect(cubit.state, isA<DeviceChangeFailed>());

    repository.failure = null;
    await cubit.setEnabled(buildDevice(), enabled: false);
    expect(cubit.state, isA<DeviceChangeSaved>());
    expect(repository.accessChanges, hasLength(2));
  });

  for (final (failure, isUnknown, expectedReloads) in const [
    (TimeoutFailure(), true, 1),
    (ServerFailure(), true, 1),
    (NotFoundFailure(), false, 1),
    (ForbiddenFailure(), false, 1),
    (TooManyRequestsFailure(), false, 0),
    (AuthFailure(), false, 0),
  ]) {
    test('${failure.runtimeType}: unknown=$isUnknown', () async {
      repository.failure = failure;

      await cubit.create(fields);

      final state = cubit.state as DeviceChangeFailed;
      expect(state.failure, failure);
      expect(state.isOutcomeUnknown, isUnknown);
      expect(reloads, expectedReloads);
    });
  }

  test('an answer after the dialog closed is not shown, but the list is still '
      'read', () async {
    final gate = Completer<void>();
    repository.gate = gate.future;
    final pending = cubit.setEnabled(buildDevice(), enabled: false);

    await cubit.close();
    gate.complete();
    await pending;

    expect(cubit.state, isA<DeviceChangeSaving>());
    expect(reloads, 1);
  });
}
