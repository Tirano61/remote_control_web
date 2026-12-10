import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/console/device_board/device_board_cubit.dart';
import 'package:remote_control_web/app/console/device_board/device_board_entry.dart';
import 'package:remote_control_web/app/console/device_detail/device_detail_cubit.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/devices/domain/usecases/load_devices.dart';
import 'package:remote_control_web/features/devices/presentation/bloc/devices/devices_bloc.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/activate_remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/close_remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/create_remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/load_current_remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/load_remote_session.dart';
import 'package:remote_control_web/features/remote_session/presentation/bloc/remote_session/remote_session_bloc.dart';
import 'package:remote_control_web/features/support/domain/entities/support_request_status.dart';
import 'package:remote_control_web/features/support/domain/usecases/assign_support_request.dart';
import 'package:remote_control_web/features/support/domain/usecases/load_support_requests.dart';
import 'package:remote_control_web/features/support/presentation/bloc/support_requests/support_requests_bloc.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/remote_session_test_doubles.dart';

const String deviceB = '660e8400-e29b-41d4-a716-446655440001';

/// WEB Prompt 31: what the device detail derives from the board.
void main() {
  late FakeDeviceRepository devices;
  late FakeSupportRequestRepository supportRequests;
  late FakeRemoteSessionRepository remoteSessions;
  late DevicesBloc devicesBloc;
  late SupportRequestsBloc supportRequestsBloc;
  late RemoteSessionBloc remoteSessionBloc;
  late DeviceBoardCubit board;
  late DeviceDetailCubit cubit;

  setUp(() {
    devices = FakeDeviceRepository()
      ..devices = [
        buildDevice(),
        buildDevice(id: deviceB, publicId: '384-729-142', isOnline: false),
      ];
    supportRequests = FakeSupportRequestRepository();
    remoteSessions = FakeRemoteSessionRepository();
    devicesBloc = DevicesBloc(loadDevices: LoadDevices(repository: devices));
    supportRequestsBloc = SupportRequestsBloc(
      loadSupportRequests: LoadSupportRequests(repository: supportRequests),
      assignSupportRequest: AssignSupportRequest(repository: supportRequests),
    );
    remoteSessionBloc = RemoteSessionBloc(
      loadCurrentRemoteSession: LoadCurrentRemoteSession(
        repository: remoteSessions,
      ),
      createRemoteSession: CreateRemoteSession(repository: remoteSessions),
      activateRemoteSession: ActivateRemoteSession(repository: remoteSessions),
      closeRemoteSession: CloseRemoteSession(repository: remoteSessions),
      loadRemoteSession: LoadRemoteSession(repository: remoteSessions),
      pendingCloseStore: InMemoryPendingRemoteSessionCloseStore(),
    );
    board = DeviceBoardCubit(
      devicesBloc: devicesBloc,
      supportRequestsBloc: supportRequestsBloc,
      remoteSessionBloc: remoteSessionBloc,
      technicianId: technicianId,
    );
    cubit = DeviceDetailCubit(deviceBoardCubit: board);
  });

  tearDown(() async {
    await cubit.close();
    await board.close();
    await devicesBloc.close();
    await supportRequestsBloc.close();
    await remoteSessionBloc.close();
  });

  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> loadAll() async {
    devicesBloc.add(const DevicesRequested());
    supportRequestsBloc.add(const SupportRequestsRequested());
    remoteSessionBloc.add(const RemoteSessionStarted());
    await settle();
  }

  test('closed until a device is opened, and it reads nothing', () async {
    await loadAll();

    expect(cubit.state.isOpen, isFalse);
    expect(cubit.state.status, DeviceDetailStatus.closed);
    expect(devices.loadCount, 1);
  });

  test('opened before the list answered: loading, then the device', () async {
    cubit.open(deviceId);
    expect(cubit.state.status, DeviceDetailStatus.loading);
    expect(cubit.state.entry, isNull);

    await loadAll();

    expect(cubit.state.status, DeviceDetailStatus.available);
    expect(cubit.state.isCurrent, isTrue);
    expect(cubit.state.entry!.device.publicId, '132-491-092');
  });

  test(
    'the very row of the board: same presence, assistance, action',
    () async {
      supportRequests.requests = [buildSupportRequest()];
      await loadAll();

      cubit.open(deviceId);

      final fromBoard = board.state.entries.firstWhere((e) => e.id == deviceId);
      expect(cubit.state.entry, fromBoard);
      expect(cubit.state.entry!.assistance, DeviceAssistance.waiting);
      expect(cubit.state.entry!.action, DeviceBoardAction.takeRequest);
      expect(cubit.state.isAssistanceKnown, isTrue);
    },
  );

  test('follows the board: presence and session changes', () async {
    supportRequests.requests = [
      buildSupportRequest(
        status: SupportRequestStatus.accepted,
        technician: technicianId,
      ),
    ];
    await loadAll();
    cubit.open(deviceId);
    expect(cubit.state.entry!.assistance, DeviceAssistance.acceptedByMe);

    remoteSessions.current = buildRemoteSession(
      status: RemoteSessionStatus.active,
      connectedAt: DateTime.utc(2026, 3, 11, 9, 34),
    );
    devices.devices = [buildDevice(isOnline: false), devices.devices[1]];
    remoteSessionBloc.add(const RemoteSessionRefreshRequested());
    devicesBloc.add(const DevicesRefreshRequested());
    await settle();

    expect(cubit.state.entry!.isOnline, isFalse);
    expect(cubit.state.entry!.assistance, DeviceAssistance.inAssistance);
    expect(cubit.state.entry!.action, DeviceBoardAction.viewAssistance);
  });

  test(
    'a device that leaves the list keeps only its last row, not current',
    () async {
      await loadAll();
      cubit.open(deviceId);

      devices.devices = [devices.devices[1]];
      devicesBloc.add(const DevicesRefreshRequested());
      await settle();

      expect(cubit.state.status, DeviceDetailStatus.missing);
      expect(cubit.state.isCurrent, isFalse);
      expect(cubit.state.entry!.device.publicId, '132-491-092');
    },
  );

  test(
    'an id that is not in the list is not found, with nothing shown',
    () async {
      await loadAll();

      cubit.open('00000000-0000-4000-8000-000000000999');

      expect(cubit.state.status, DeviceDetailStatus.missing);
      expect(cubit.state.entry, isNull);
    },
  );

  test('another device replaces everything of the previous one', () async {
    await loadAll();
    cubit.open(deviceId);
    devices.devices = [devices.devices[1]];
    devicesBloc.add(const DevicesRefreshRequested());
    await settle();
    expect(cubit.state.entry, isNotNull);

    // Back to a device id that is gone: the previous device's row must not
    // be carried over to another id.
    cubit.open(deviceB);
    expect(cubit.state.entry!.id, deviceB);
    cubit.open(deviceId);
    expect(cubit.state.status, DeviceDetailStatus.missing);
    expect(cubit.state.entry, isNull);
  });

  test(
    'a first load failure is unavailable; a refresh failure keeps the row',
    () async {
      devices.failure = const NetworkFailure();
      devices.failureAfterFirstLoad = null;
      cubit.open(deviceId);
      await loadAll();
      expect(cubit.state.status, DeviceDetailStatus.unavailable);
      expect(cubit.state.loadFailure, isA<NetworkFailure>());

      devices.failure = null;
      devicesBloc.add(const DevicesRefreshRequested());
      await settle();
      expect(cubit.state.status, DeviceDetailStatus.available);

      devices.failure = const ServerFailure();
      devicesBloc.add(const DevicesRefreshRequested());
      await settle();
      expect(cubit.state.status, DeviceDetailStatus.available);
      expect(cubit.state.refreshFailure, isA<ServerFailure>());
      expect(cubit.state.entry!.isOnline, isTrue);
    },
  );

  test('dismiss goes back to the board', () async {
    await loadAll();
    cubit.open(deviceId);

    cubit.dismiss();

    expect(cubit.state.isOpen, isFalse);
    expect(cubit.state.entry, isNull);
  });

  test('closing it stops following the board', () async {
    await loadAll();
    cubit.open(deviceId);

    await cubit.close();
    devicesBloc.add(const DevicesRefreshRequested());
    await settle();

    expect(cubit.isListening, isFalse);
    expect(cubit.isClosed, isTrue);
  });
}
