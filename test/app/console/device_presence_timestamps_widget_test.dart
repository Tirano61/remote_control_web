import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/composition_root.dart';
import 'package:remote_control_web/app/remote_control_app.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/presentation/widgets/presence_indicator.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/remote_session_history/presentation/widgets/device_history_section.dart';
import 'package:remote_control_web/features/signaling/data/technician_signaling_client_impl.dart';

import '../../support/auth_test_doubles.dart';
import '../../support/console_test_doubles.dart';
import '../../support/device_administration_test_doubles.dart';
import '../../support/device_applications_test_doubles.dart';
import '../../support/history_test_doubles.dart';
import '../../support/ice_configuration_test_doubles.dart';
import '../../support/realtime_test_doubles.dart';
import '../../support/remote_session_test_doubles.dart';
import '../../support/user_administration_test_doubles.dart';
import '../../support/webrtc_test_doubles.dart';

const String deviceB = '660e8400-e29b-41d4-a716-446655440001';
const String requestB = '9a14e45f-ceea-4d3c-b4e2-2f4b3c9a1d78';

/// In UTC−3, the zone the console is pumped with.
final DateTime c1 = DateTime.utc(2026, 12, 10, 12, 35); // 10/12/2026 09:35
final DateTime d1 = DateTime.utc(2026, 12, 10, 13, 2); //  10/12/2026 10:02
final DateTime c2 = DateTime.utc(2026, 12, 10, 13, 40); // 10/12/2026 10:40

/// WEB Prompt 32: `lastConnectedAt` / `lastDisconnectedAt` on the board and
/// in the device detail, through the whole console with fakes.
void main() {
  late FakeAuthRemoteDataSource auth;
  late InMemoryUserTokenStorage storage;
  late FakeDeviceRepository devices;
  late FakeSupportRequestRepository supportRequests;
  late FakeRemoteSessionHistoryRepository history;
  late FakeTechnicianRealtimeClient realtime;

  setUp(() {
    auth = FakeAuthRemoteDataSource()..checkStatusResponse = technicianSession;
    storage = InMemoryUserTokenStorage()..token = 'stored-user-jwt';
    devices = FakeDeviceRepository();
    supportRequests = FakeSupportRequestRepository();
    history = FakeRemoteSessionHistoryRepository();
    realtime = FakeTechnicianRealtimeClient();
  });

  Future<void> settleUi(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  Future<void> pumpConsole(
    WidgetTester tester, {
    Size size = const Size(1600, 1200),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      RemoteControlApp(
        dependencies: AppDependencies(
          config: const AppConfig(backendBaseUrl: 'http://localhost:3000'),
          authRepository: AuthRepositoryImpl(
            remoteDataSource: auth,
            tokenStorage: storage,
          ),
          deviceRepository: devices,
          deviceApplicationsRepository: FakeDeviceApplicationsRepository(),
          deviceAdministrationRepository: FakeDeviceAdministrationRepository(),
          userAdministrationRepository: FakeUserAdministrationRepository(),
          supportRequestRepository: supportRequests,
          remoteSessionRepository: FakeRemoteSessionRepository(),
          remoteSessionHistoryRepository: history,
          pendingRemoteSessionCloseStore:
              InMemoryPendingRemoteSessionCloseStore(),
          technicianRealtimeClient: realtime,
          technicianSignalingClient: TechnicianSignalingClientImpl(
            transport: realtime,
          ),
          webRtcPeerClient: FakeWebRtcPeerClient(),
          iceConfigurationRepository: FakeIceConfigurationRepository(),
          remoteVideoRendererFactory: FakeRemoteVideoRendererFactory().create,
          localCalendar: const FixedOffsetLocalCalendar(Duration(hours: -3)),
        ),
      ),
    );
    await settleUi(tester);
    realtime.emitConnected();
    await settleUi(tester);
  }

  Finder line(String id) => find.byKey(ValueKey('device_presence_history_$id'));

  String rowLine(WidgetTester tester, String id) => tester
      .widget<Text>(find.descendant(of: line(id), matching: find.byType(Text)))
      .data!;

  String rowTooltip(WidgetTester tester, String id) => tester
      .widget<Tooltip>(
        find.descendant(of: line(id), matching: find.byType(Tooltip)),
      )
      .message!;

  Finder detail() => find.byKey(const Key('device_detail_scroll_view'));

  Finder inDetail(Finder finder) =>
      find.descendant(of: detail(), matching: finder);

  String fieldValue(WidgetTester tester, String key) => tester
      .widget<SelectableText>(find.byKey(Key('device_detail_field_$key')))
      .data!;

  bool rowOnline(WidgetTester tester, String id) => tester
      .widget<PresenceIndicator>(
        find.descendant(
          of: find.byKey(ValueKey('device_board_tile_$id')),
          matching: find.byType(PresenceIndicator),
        ),
      )
      .isOnline;

  bool detailOnline(WidgetTester tester) => tester
      .widget<PresenceIndicator>(
        find.byKey(const Key('device_detail_presence')),
      )
      .isOnline;

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await settleUi(tester);
  }

  Future<void> openDetail(WidgetTester tester, String id) =>
      tapVisible(tester, find.byKey(ValueKey('device_open_detail_$id')));

  Future<void> backToPanel(WidgetTester tester) =>
      tapVisible(tester, find.byKey(const Key('device_detail_back')));

  Future<void> presenceChanged(WidgetTester tester, String id) async {
    realtime.emitDevicePresenceUpdated(id);
    await settleUi(tester);
  }

  group('A, 7-9, 27. what each device shows', () {
    testWidgets('A/9. never connected: No disponible in row and detail', (
      tester,
    ) async {
      devices.devices = [buildDevice(isOnline: false)];
      await pumpConsole(tester);

      expect(rowLine(tester, deviceId), 'Última conexión: No disponible');
      expect(
        rowTooltip(tester, deviceId),
        'Última conexión: No disponible\n'
        'Última desconexión detectada: No disponible',
      );

      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'last_connected'), 'No disponible');
      expect(fieldValue(tester, 'last_disconnected'), 'No disponible');
      expect(
        inDetail(find.textContaining('ninguna conexión de este dispositivo')),
        findsOneWidget,
      );
      // updatedAt is still the record change, never a connection time.
      expect(fieldValue(tester, 'updated_at'), '11/03/2026 06:20');
    });

    testWidgets('7. online: the last connection, the old disconnection kept '
        'as history', (tester) async {
      devices.devices = [
        buildDevice(lastConnectedAt: c2, lastDisconnectedAt: d1),
      ];
      await pumpConsole(tester);

      expect(rowOnline(tester, deviceId), isTrue);
      expect(rowLine(tester, deviceId), 'Última conexión: 10/12/2026 10:40');

      await openDetail(tester, deviceId);
      expect(detailOnline(tester), isTrue);
      expect(fieldValue(tester, 'last_connected'), '10/12/2026 10:40');
      // Not hidden while connected, and not shown as a current disconnection.
      expect(fieldValue(tester, 'last_disconnected'), '10/12/2026 10:02');
      expect(
        inDetail(
          find.text(
            'Desconexión anterior: el dispositivo está conectado ahora.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        inDetail(find.textContaining('posterior al inicio de la conexión')),
        findsOneWidget,
      );
    });

    testWidgets('8. offline: the detected disconnection', (tester) async {
      devices.devices = [
        buildDevice(
          isOnline: false,
          lastConnectedAt: c1,
          lastDisconnectedAt: d1,
        ),
      ];
      await pumpConsole(tester);

      expect(rowOnline(tester, deviceId), isFalse);
      expect(
        rowLine(tester, deviceId),
        'Última desconexión detectada: 10/12/2026 10:02',
      );
      expect(
        rowTooltip(tester, deviceId),
        'Última conexión: 10/12/2026 09:35\n'
        'Última desconexión detectada: 10/12/2026 10:02',
      );

      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'last_connected'), '10/12/2026 09:35');
      expect(fieldValue(tester, 'last_disconnected'), '10/12/2026 10:02');
      expect(
        inDetail(find.textContaining('detectó la desconexión')),
        findsOneWidget,
      );
    });

    testWidgets('a crash: the end was not recorded, nothing invented', (
      tester,
    ) async {
      devices.devices = [
        buildDevice(
          isOnline: false,
          lastConnectedAt: c2,
          lastDisconnectedAt: d1,
        ),
      ];
      await pumpConsole(tester);

      expect(
        rowLine(tester, deviceId),
        'Última conexión: 10/12/2026 10:40 · desconexión no registrada',
      );
      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'last_disconnected'), '10/12/2026 10:02');
      expect(
        inDetail(find.textContaining('Anterior a la última conexión')),
        findsOneWidget,
      );
    });

    testWidgets('27. an answer of the old contract: presence as before, '
        'dates unknown', (tester) async {
      devices.devices = [
        buildDevice(),
        buildDevice(id: deviceB, publicId: '384-729-142', isOnline: false),
      ];
      await pumpConsole(tester);

      expect(rowOnline(tester, deviceId), isTrue);
      expect(rowOnline(tester, deviceB), isFalse);
      expect(rowLine(tester, deviceId), 'Última conexión: No disponible');
      expect(rowLine(tester, deviceB), 'Última conexión: No disponible');
      expect(find.text('2 registrados · 1 conectado'), findsOneWidget);
    });
  });

  group('13-18. realtime and REST order', () {
    testWidgets('13-15. device:presence-updated: row and detail follow with '
        'one GET per event', (tester) async {
      devices.devices = [buildDevice(lastConnectedAt: c1)];
      await pumpConsole(tester);
      await openDetail(tester, deviceId);
      final loads = devices.loadCount;
      final historyReads = history.requests.length;
      expect(fieldValue(tester, 'last_connected'), '10/12/2026 09:35');
      expect(fieldValue(tester, 'last_disconnected'), 'No disponible');

      // 12. The tablet disconnects.
      devices.devices = [
        buildDevice(
          isOnline: false,
          lastConnectedAt: c1,
          lastDisconnectedAt: d1,
        ),
      ];
      await presenceChanged(tester, deviceId);

      expect(devices.loadCount, loads + 1);
      expect(find.byKey(const Key('device_detail_presence')), findsOneWidget);
      expect(detailOnline(tester), isFalse);
      expect(fieldValue(tester, 'last_disconnected'), '10/12/2026 10:02');

      // 10. It reconnects.
      devices.devices = [
        buildDevice(lastConnectedAt: c2, lastDisconnectedAt: d1),
      ];
      await presenceChanged(tester, deviceId);

      expect(devices.loadCount, loads + 2);
      expect(detailOnline(tester), isTrue);
      expect(fieldValue(tester, 'last_connected'), '10/12/2026 10:40');
      expect(fieldValue(tester, 'last_disconnected'), '10/12/2026 10:02');
      // Presence never re-reads the history of the device.
      expect(history.requests, hasLength(historyReads));

      // 14. The board says the same.
      await backToPanel(tester);
      expect(rowOnline(tester, deviceId), isTrue);
      expect(rowLine(tester, deviceId), 'Última conexión: 10/12/2026 10:40');
      expect(devices.loadDeviceCount, 0);
    });

    testWidgets('11/E. a second socket emits no event: nothing is read until '
        'the next reload', (tester) async {
      devices.devices = [buildDevice(lastConnectedAt: c1)];
      await pumpConsole(tester);
      final loads = devices.loadCount;

      // The backend moved lastConnectedAt (second socket) without any event.
      devices.devices = [buildDevice(lastConnectedAt: c2)];
      await tester.pump(const Duration(seconds: 30));
      await settleUi(tester);

      // No polling, no timer: the row keeps the value it read.
      expect(devices.loadCount, loads);
      expect(rowLine(tester, deviceId), 'Última conexión: 10/12/2026 09:35');

      // ACTUALIZAR (or any later reload) brings it.
      await tapVisible(tester, find.byKey(const Key('devices_refresh_button')));
      expect(devices.loadCount, loads + 1);
      expect(rowLine(tester, deviceId), 'Última conexión: 10/12/2026 10:40');
    });

    testWidgets('17. an older GET answering last cannot win', (tester) async {
      devices.devices = [
        buildDevice(
          isOnline: false,
          lastConnectedAt: c1,
          lastDisconnectedAt: d1,
        ),
      ];
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      // A GET leaves while the device is still offline, and stays in flight.
      final gate = Completer<void>();
      devices.loadGate = gate.future;
      realtime.emitDevicePresenceUpdated(deviceId);
      await settleUi(tester);

      // The device reconnects; its event arrives during that GET.
      devices
        ..devices = [buildDevice(lastConnectedAt: c2, lastDisconnectedAt: d1)]
        ..loadGate = null;
      realtime.emitDevicePresenceUpdated(deviceId);
      await settleUi(tester);

      gate.complete();
      await settleUi(tester);

      expect(devices.loadCount, 3);
      expect(detailOnline(tester), isTrue);
      expect(fieldValue(tester, 'last_connected'), '10/12/2026 10:40');
      await backToPanel(tester);
      expect(rowLine(tester, deviceId), 'Última conexión: 10/12/2026 10:40');
    });

    testWidgets('18. a temporary REST error keeps the last dates; the next '
        'read brings the new ones', (tester) async {
      devices.devices = [buildDevice(lastConnectedAt: c1)];
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      devices
        ..failure = const NetworkFailure()
        ..devices = [
          buildDevice(
            isOnline: false,
            lastConnectedAt: c1,
            lastDisconnectedAt: d1,
          ),
        ];
      await presenceChanged(tester, deviceId);

      expect(
        find.byKey(const Key('device_detail_refresh_failure')),
        findsOneWidget,
      );
      expect(fieldValue(tester, 'last_connected'), '10/12/2026 09:35');
      expect(fieldValue(tester, 'last_disconnected'), 'No disponible');
      expect(detailOnline(tester), isTrue);

      devices.failure = null;
      await presenceChanged(tester, deviceId);

      expect(
        find.byKey(const Key('device_detail_refresh_failure')),
        findsNothing,
      );
      expect(detailOnline(tester), isFalse);
      expect(fieldValue(tester, 'last_disconnected'), '10/12/2026 10:02');
    });

    testWidgets('16. switching devices quickly: only the open one\'s dates', (
      tester,
    ) async {
      devices.devices = [
        buildDevice(lastConnectedAt: c2, lastDisconnectedAt: d1),
        buildDevice(
          id: deviceB,
          name: 'Bodega Norte',
          publicId: '384-729-142',
          isOnline: false,
        ),
      ];
      await pumpConsole(tester);

      await openDetail(tester, deviceId);
      await backToPanel(tester);
      await openDetail(tester, deviceB);
      expect(fieldValue(tester, 'last_connected'), 'No disponible');
      expect(fieldValue(tester, 'last_disconnected'), 'No disponible');
      expect(inDetail(find.textContaining('10/12/2026')), findsNothing);

      // A presence change of the other device while B is open.
      devices.devices = [
        buildDevice(
          isOnline: false,
          lastConnectedAt: c2,
          lastDisconnectedAt: DateTime.utc(2026, 12, 10, 14),
        ),
        devices.devices[1],
      ];
      await presenceChanged(tester, deviceId);
      expect(inDetail(find.textContaining('10/12/2026')), findsNothing);

      await backToPanel(tester);
      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'last_disconnected'), '10/12/2026 11:00');
      expect(history.requests.map((request) => request.deviceId), [
        deviceId,
        deviceB,
        deviceId,
      ]);
    });

    testWidgets('a device that left the list: its dates, nothing about now', (
      tester,
    ) async {
      devices.devices = [
        buildDevice(lastConnectedAt: c2, lastDisconnectedAt: d1),
      ];
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      devices.devices = [];
      await presenceChanged(tester, deviceId);

      expect(find.byKey(const Key('device_detail_missing')), findsOneWidget);
      expect(fieldValue(tester, 'last_connected'), '10/12/2026 10:40');
      expect(fieldValue(tester, 'last_disconnected'), '10/12/2026 10:02');
      expect(inDetail(find.textContaining('conectado ahora')), findsNothing);
      expect(inDetail(find.textContaining('conexión actual')), findsNothing);
    });
  });

  group('19-20. responsive', () {
    for (final size in const [
      Size(1920, 1080),
      Size(1000, 900),
      Size(420, 900),
    ]) {
      testWidgets('nothing overflows at ${size.width.toInt()} px', (
        tester,
      ) async {
        devices.devices = [
          buildDevice(
            name:
                'Tablet con un nombre larguísimo que no cabe en ninguna línea '
                'de la fila',
            isOnline: false,
            lastConnectedAt: c2,
            lastDisconnectedAt: d1,
          ),
          buildDevice(
            id: deviceB,
            publicId: '384-729-142',
            lastConnectedAt: c1,
          ),
        ];
        supportRequests.requests = [buildSupportRequest(onDevice: deviceB)];
        await pumpConsole(tester, size: size);

        expect(tester.takeException(), isNull);
        expect(
          rowLine(tester, deviceId),
          'Última conexión: 10/12/2026 10:40 · desconexión no registrada',
        );
        expect(rowLine(tester, deviceB), 'Última conexión: 10/12/2026 09:35');

        await openDetail(tester, deviceId);
        expect(tester.takeException(), isNull);
        expect(fieldValue(tester, 'last_connected'), '10/12/2026 10:40');
        expect(fieldValue(tester, 'last_disconnected'), '10/12/2026 10:02');
      });
    }
  });

  group('21-26. what was there stays as it was', () {
    void twoDevicesWithRequests() {
      devices.devices = [
        // Online, with a disconnection newer than its connection: still
        // online, still takeable.
        buildDevice(
          name: 'Tablet Tolva',
          lastConnectedAt: c1,
          lastDisconnectedAt: d1,
        ),
        // Offline, with a very recent connection: still offline, not
        // takeable.
        buildDevice(
          id: deviceB,
          name: 'Bodega Norte',
          publicId: '384-729-142',
          isOnline: false,
          lastConnectedAt: c2,
        ),
      ];
      supportRequests.requests = [
        buildSupportRequest(),
        buildSupportRequest(
          id: requestB,
          onDevice: deviceB,
          isDeviceOnline: false,
        ),
      ];
    }

    testWidgets('21/26. actions follow isOnline, never the dates', (
      tester,
    ) async {
      twoDevicesWithRequests();
      await pumpConsole(tester);

      final takeA = find.byKey(
        const ValueKey('board_assign_button_$requestId'),
      );
      final takeB = find.byKey(const ValueKey('board_assign_button_$requestB'));
      expect(tester.widget<FilledButton>(takeA).onPressed, isNotNull);
      expect(tester.widget<FilledButton>(takeB).onPressed, isNull);

      await tapVisible(tester, takeA);
      expect(supportRequests.assignedIds, [requestId]);

      await openDetail(tester, deviceB);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('detail_assign_button_$requestB')),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('22. filters count presence, not dates', (tester) async {
      twoDevicesWithRequests();
      await pumpConsole(tester);

      expect(find.text('Conectados (1)'), findsOneWidget);
      expect(find.text('Desconectados (1)'), findsOneWidget);
      await tapVisible(tester, find.byKey(const Key('device_filter_offline')));
      expect(line(deviceB), findsOneWidget);
      expect(line(deviceId), findsNothing);
      await tapVisible(tester, find.byKey(const Key('device_filter_online')));
      expect(line(deviceId), findsOneWidget);
      expect(line(deviceB), findsNothing);
    });

    testWidgets('23. search as before; a date is not a search field', (
      tester,
    ) async {
      twoDevicesWithRequests();
      await pumpConsole(tester);

      await tester.enterText(
        find.byKey(const Key('device_search_field')),
        '384',
      );
      await settleUi(tester);
      expect(line(deviceB), findsOneWidget);
      expect(line(deviceId), findsNothing);

      await tester.enterText(
        find.byKey(const Key('device_search_field')),
        '10/12/2026',
      );
      await settleUi(tester);
      expect(find.byKey(const Key('device_board_no_results')), findsOneWidget);
    });

    testWidgets('24-25. the detail reads its history once and no device '
        'endpoint; idle reads nothing', (tester) async {
      twoDevicesWithRequests();
      await pumpConsole(tester);
      expect(devices.loadCount, 1);
      expect(supportRequests.loadCount, 1);

      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'last_connected'), '10/12/2026 09:35');
      expect(history.requests, hasLength(1));
      expect(history.requests.single.deviceId, deviceId);
      expect(inDetail(find.byType(DeviceHistorySection)), findsOneWidget);

      await tester.pump(const Duration(seconds: 30));
      await settleUi(tester);
      expect(devices.loadCount, 1);
      expect(devices.loadDeviceCount, 0);
      expect(supportRequests.loadCount, 1);
      expect(history.requests, hasLength(1));
    });
  });
}
