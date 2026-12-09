import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/console/device_board/device_board_cubit.dart';
import 'package:remote_control_web/app/console/device_board/device_board_entry.dart';
import 'package:remote_control_web/app/console/device_board/device_board_query.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/devices/domain/usecases/load_devices.dart';
import 'package:remote_control_web/features/devices/presentation/bloc/devices/devices_bloc.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_ended_by.dart';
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

void main() {
  late FakeDeviceRepository devices;
  late FakeSupportRequestRepository supportRequests;
  late FakeRemoteSessionRepository remoteSessions;
  late DevicesBloc devicesBloc;
  late SupportRequestsBloc supportRequestsBloc;
  late RemoteSessionBloc remoteSessionBloc;

  setUp(() {
    devices = FakeDeviceRepository();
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
  });

  tearDown(() async {
    await devicesBloc.close();
    await supportRequestsBloc.close();
    await remoteSessionBloc.close();
  });

  DeviceBoardCubit buildCubit() => DeviceBoardCubit(
    devicesBloc: devicesBloc,
    supportRequestsBloc: supportRequestsBloc,
    remoteSessionBloc: remoteSessionBloc,
    technicianId: technicianId,
  );

  /// Lets every queued BLoC event and stream delivery run.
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

  group('initial state', () {
    test('is loading and claims no figure before anything answered', () async {
      final cubit = buildCubit();

      expect(cubit.state.status, DeviceBoardStatus.loading);
      expect(cubit.state.entries, isEmpty);
      expect(cubit.state.summary.onlineDevices, isNull);
      expect(cubit.state.summary.offlineDevices, isNull);
      expect(cubit.state.summary.pendingRequests, isNull);
      expect(cubit.state.summary.ownLiveSessions, isNull);
      expect(cubit.state.isAssistanceKnown, isFalse);
      await cubit.close();
    });

    test('lists every device with its presence and the summary', () async {
      devices.devices = [
        buildDevice(isOnline: true),
        buildDevice(id: deviceB, publicId: '222-222-222', isOnline: false),
      ];
      supportRequests.requests = [buildSupportRequest()];
      final cubit = buildCubit();

      await loadAll();

      final state = cubit.state;
      expect(state.status, DeviceBoardStatus.loaded);
      expect(state.entries.map((e) => (e.id, e.isOnline)), [
        (deviceId, true),
        (deviceB, false),
      ]);
      expect(state.entries.first.assistance, DeviceAssistance.waiting);
      expect(state.isAssistanceKnown, isTrue);
      expect(state.summary.onlineDevices, 1);
      expect(state.summary.offlineDevices, 1);
      expect(state.summary.pendingRequests, 1);
      expect(state.summary.ownLiveSessions, 0);
      // The board makes no request of its own.
      expect(devices.loadCount, 1);
      expect(supportRequests.loadCount, 1);
      await cubit.close();
    });
  });

  group('failures', () {
    test('a first load failure is reported, with nothing invented', () async {
      devices.failure = const NetworkFailure();
      final cubit = buildCubit();

      await loadAll();

      expect(cubit.state.status, DeviceBoardStatus.failure);
      expect(cubit.state.loadFailure, isA<NetworkFailure>());
      expect(cubit.state.summary.onlineDevices, isNull);
      await cubit.close();
    });

    test('retry after a failure loads the rows', () async {
      devices
        ..failure = const NetworkFailure()
        ..failureAfterFirstLoad = null;
      final cubit = buildCubit();
      await loadAll();
      expect(cubit.state.status, DeviceBoardStatus.failure);

      devices
        ..failure = null
        ..devices = [buildDevice()];
      devicesBloc.add(const DevicesRefreshRequested());
      await settle();

      expect(cubit.state.status, DeviceBoardStatus.loaded);
      expect(cubit.state.entries, hasLength(1));
      expect(cubit.state.loadFailure, isNull);
      await cubit.close();
    });

    test('a failed refresh keeps the rows and flags the figures', () async {
      devices
        ..devices = [buildDevice()]
        ..failureAfterFirstLoad = const NetworkFailure();
      final cubit = buildCubit();
      await loadAll();

      devicesBloc.add(const DevicesRefreshRequested());
      await settle();

      expect(cubit.state.status, DeviceBoardStatus.loaded);
      expect(cubit.state.entries, hasLength(1));
      expect(cubit.state.refreshFailure, isA<NetworkFailure>());
      expect(cubit.state.summary.devicesOutdated, isTrue);
      expect(cubit.state.summary.onlineDevices, 1);
      await cubit.close();
    });

    test('a failed queue leaves the assistance column unknown', () async {
      devices.devices = [buildDevice()];
      supportRequests.loadFailure = const NetworkFailure();
      final cubit = buildCubit();

      await loadAll();

      expect(cubit.state.status, DeviceBoardStatus.loaded);
      expect(cubit.state.isAssistanceKnown, isFalse);
      expect(cubit.state.summary.pendingRequests, isNull);
      await cubit.close();
    });
  });

  group('changes reach the board', () {
    test('a presence change re-read by DevicesBloc', () async {
      devices.devices = [buildDevice(isOnline: false)];
      final cubit = buildCubit();
      await loadAll();
      expect(cubit.state.entries.single.isOnline, isFalse);

      devices.devices = [buildDevice(isOnline: true)];
      devicesBloc.add(const DevicesRefreshRequested());
      await settle();

      expect(cubit.state.entries.single.isOnline, isTrue);
      expect(cubit.state.summary.onlineDevices, 1);
      expect(cubit.state.summary.offlineDevices, 0);
      await cubit.close();
    });

    test('a session that starts and is then closed by the system', () async {
      devices.devices = [buildDevice()];
      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.accepted,
          technician: technicianId,
        ),
      ];
      final cubit = buildCubit();
      await loadAll();
      expect(
        cubit.state.entries.single.action,
        DeviceBoardAction.startAssistance,
      );

      remoteSessions.current = buildRemoteSession(
        status: RemoteSessionStatus.active,
      );
      remoteSessionBloc.add(const RemoteSessionRefreshRequested());
      await settle();
      expect(cubit.state.entries.single.assistance,
          DeviceAssistance.inAssistance);
      expect(cubit.state.summary.ownLiveSessions, 1);

      // SYSTEM close: REST no longer lists it and the request is COMPLETED.
      remoteSessions.current = null;
      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.completed,
          technician: technicianId,
        ),
      ];
      remoteSessionBloc.add(
        RemoteSessionClosedReported(
          remoteSessionId,
          endedBy: RemoteSessionEndedBy.system.wireValue,
        ),
      );
      supportRequestsBloc.add(const SupportRequestsRefreshRequested());
      await settle();

      final entry = cubit.state.entries.single;
      expect(entry.assistance, DeviceAssistance.none);
      expect(entry.hasLiveSession, isFalse);
      expect(entry.action, DeviceBoardAction.none);
      expect(cubit.state.summary.ownLiveSessions, 0);
      await cubit.close();
    });

    test('the order in which the sources answer does not matter', () async {
      devices.devices = [buildDevice()];
      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.accepted,
          technician: technicianId,
        ),
      ];
      remoteSessions.current = buildRemoteSession(
        status: RemoteSessionStatus.active,
      );

      // Session first, devices last: the session is already known when the
      // device rows arrive, and is applied to them.
      final cubit = buildCubit();
      remoteSessionBloc.add(const RemoteSessionStarted());
      await settle();
      expect(cubit.state.entries, isEmpty);
      expect(cubit.state.summary.ownLiveSessions, 1);
      supportRequestsBloc.add(const SupportRequestsRequested());
      await settle();
      devicesBloc.add(const DevicesRequested());
      await settle();

      expect(
        cubit.state.entries.single.assistance,
        DeviceAssistance.inAssistance,
      );
      await cubit.close();
    });
  });

  group('search and filter', () {
    setUp(() {
      devices.devices = [
        buildDevice(name: 'Tolva', isOnline: true),
        buildDevice(
          id: deviceB,
          publicId: '384-729-142',
          name: 'Bodega',
          isOnline: false,
        ),
      ];
    });

    test('survive a reload of the data', () async {
      final cubit = buildCubit();
      await loadAll();

      cubit
        ..searchChanged('bod')
        ..filterSelected(DeviceBoardFilter.offline);
      expect(cubit.state.visible.map((e) => e.id), [deviceB]);

      devicesBloc.add(const DevicesRefreshRequested());
      await settle();

      expect(cubit.state.query.text, 'bod');
      expect(cubit.state.query.filter, DeviceBoardFilter.offline);
      expect(cubit.state.visible.map((e) => e.id), [deviceB]);
      await cubit.close();
    });

    test('a device going online leaves the offline filter', () async {
      final cubit = buildCubit();
      await loadAll();
      cubit.filterSelected(DeviceBoardFilter.offline);
      expect(cubit.state.visible, hasLength(1));

      devices.devices = [
        buildDevice(name: 'Tolva', isOnline: true),
        buildDevice(id: deviceB, publicId: '384-729-142', isOnline: true),
      ];
      devicesBloc.add(const DevicesRefreshRequested());
      await settle();

      expect(cubit.state.visible, isEmpty);
      expect(cubit.state.counts[DeviceBoardFilter.online], 2);
      await cubit.close();
    });

    test('clearing goes back to every device', () async {
      final cubit = buildCubit();
      await loadAll();
      cubit
        ..searchChanged('nada')
        ..filterSelected(DeviceBoardFilter.online);
      expect(cubit.state.visible, isEmpty);

      cubit.queryCleared();

      expect(cubit.state.query, const DeviceBoardQuery());
      expect(cubit.state.visible, hasLength(2));
      await cubit.close();
    });
  });

  group('clean-up', () {
    test('closing cancels the subscriptions to the three BLoCs', () async {
      devices.devices = [buildDevice()];
      final cubit = buildCubit();
      await loadAll();
      expect(cubit.isListening, isTrue);

      await cubit.close();

      expect(cubit.isListening, isFalse);
      // The sources keep working and the closed cubit is not touched.
      devicesBloc.add(const DevicesRefreshRequested());
      supportRequestsBloc.add(const SupportRequestsRefreshRequested());
      remoteSessionBloc.add(const RemoteSessionRefreshRequested());
      await settle();
      expect(cubit.isClosed, isTrue);
    });

    test('the sources may close first without errors', () async {
      final cubit = buildCubit();
      await loadAll();
      final errors = <Object>[];
      await runZonedGuarded(() async {
        await devicesBloc.close();
        await supportRequestsBloc.close();
        await remoteSessionBloc.close();
        await settle();
        await cubit.close();
      }, (error, _) => errors.add(error));

      expect(errors, isEmpty);
    });
  });
}
