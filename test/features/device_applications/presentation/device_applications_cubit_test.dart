import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/device_applications/domain/usecases/load_device_applications.dart';
import 'package:remote_control_web/features/device_applications/presentation/bloc/device_applications/device_applications_cubit.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/device_applications_test_doubles.dart';

void main() {
  late FakeDeviceApplicationsRepository repository;
  late DeviceApplicationsCubit cubit;

  setUp(() {
    repository = FakeDeviceApplicationsRepository()
      ..inventory = buildInventory();
    cubit = DeviceApplicationsCubit(
      deviceId: deviceId,
      loadDeviceApplications: LoadDeviceApplications(repository: repository),
    );
  });

  tearDown(() => cubit.close());

  test('asks for nothing by itself, and once for its device', () async {
    expect(repository.requestedIds, isEmpty);

    await cubit.loadOnce();
    await cubit.loadOnce();

    expect(repository.requestedIds, [deviceId]);
    expect(cubit.state.inventory, buildInventory());
  });

  test('one request at a time', () async {
    final gate = Completer<void>();
    repository.gate = gate.future;

    final first = cubit.loadOnce();
    unawaited(cubit.refresh());
    unawaited(cubit.loadOnce());
    expect(cubit.state.isLoading, isTrue);
    gate.complete();
    await first;

    expect(repository.requestedIds, hasLength(1));
    expect(cubit.state.isLoading, isFalse);
  });

  test('a failed refresh keeps the inventory, and a good one clears the '
      'failure', () async {
    await cubit.loadOnce();
    repository.failure = const NetworkFailure();
    await cubit.refresh();

    expect(cubit.state.inventory, buildInventory());
    expect(cubit.state.failure, isA<NetworkFailure>());

    final newer = buildInventory(reportedAt: DateTime.utc(2026, 12, 24));
    repository
      ..failure = null
      ..inventory = newer;
    await cubit.refresh();

    expect(cubit.state, DeviceApplicationsViewState(inventory: newer));
  });

  test('a failed first read is not repeated without being asked to', () async {
    repository.failure = const ServerFailure();
    await cubit.loadOnce();
    await cubit.loadOnce();
    expect(repository.requestedIds, hasLength(1));

    repository.failure = null;
    await cubit.refresh();
    expect(cubit.state.inventory, isNotNull);
    expect(cubit.state.failure, isNull);
  });

  test('an answer after closing goes nowhere', () async {
    final gate = Completer<void>();
    repository.gate = gate.future;
    final read = cubit.loadOnce();
    await cubit.close();
    gate.complete();
    await read;
    expect(cubit.state.inventory, isNull);
  });
}
