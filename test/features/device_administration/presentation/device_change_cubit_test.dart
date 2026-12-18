import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';
import 'package:remote_control_web/features/device_administration/domain/usecases/create_device.dart';
import 'package:remote_control_web/features/device_administration/domain/usecases/set_device_enabled.dart';
import 'package:remote_control_web/features/device_administration/domain/usecases/update_device.dart';
import 'package:remote_control_web/features/device_administration/presentation/bloc/device_change/device_change_cubit.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/device_administration_test_doubles.dart';

void main() {
  late FakeDeviceAdministrationRepository repository;
  late DeviceChangeCubit cubit;
  late int reloads;

  setUp(() {
    repository = FakeDeviceAdministrationRepository();
    reloads = 0;
    cubit = DeviceChangeCubit(
      createDevice: CreateDevice(repository: repository),
      updateDevice: UpdateDevice(repository: repository),
      setDeviceEnabled: SetDeviceEnabled(repository: repository),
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
