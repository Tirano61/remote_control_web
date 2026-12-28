import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/composition_root.dart';
import 'package:remote_control_web/app/console/device_board/device_diagnostics_presentation.dart';
import 'package:remote_control_web/app/console/device_board/widgets/device_diagnostics_widgets.dart';
import 'package:remote_control_web/app/remote_control_app.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/presentation/widgets/presence_indicator.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/devices/domain/entities/device.dart';
import 'package:remote_control_web/features/devices/domain/entities/device_diagnostics.dart';
import 'package:remote_control_web/features/remote_session_history/presentation/format/history_labels.dart';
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

/// The zone the console is pumped with.
const FixedOffsetLocalCalendar calendar = FixedOffsetLocalCalendar(
  Duration(hours: -3),
);

/// WEB Prompt 33: the `diagnostics` of `GET /devices` on the board and in the
/// device detail, through the whole console with fakes.
///
/// Widgets measure the age of a report against the real clock, so reports
/// are placed relative to it, with wide margins around every threshold.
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

  /// [age] before the real clock.
  DateTime ago(Duration age) => DateTime.now().toUtc().subtract(age);

  DeviceDiagnostics full({
    Duration age = const Duration(minutes: 2),
    int? battery = 78,
    bool? isCharging = true,
    String? version = '1.4.8',
    String? build = '48',
  }) => DeviceDiagnostics(
    appVersion: version,
    appBuildNumber: build,
    batteryLevel: battery,
    isCharging: isCharging,
    reportedAt: ago(age),
  );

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
          localCalendar: calendar,
        ),
      ),
    );
    await settleUi(tester);
    realtime.emitConnected();
    await settleUi(tester);
  }

  // -- Finders ---------------------------------------------------------------

  Finder rowDiagnostics(String id) =>
      find.byKey(ValueKey('device_diagnostics_$id'));

  Finder tile(String id) => find.byKey(ValueKey('device_board_tile_$id'));

  /// The texts of a row's diagnostics line, in order.
  List<String> rowTexts(WidgetTester tester, String id) => tester
      .widgetList<Text>(
        find.descendant(of: rowDiagnostics(id), matching: find.byType(Text)),
      )
      .map((text) => text.data!)
      .toList();

  String rowTooltip(WidgetTester tester, String id) => tester
      .widget<Tooltip>(
        find
            .descendant(of: rowDiagnostics(id), matching: find.byType(Tooltip))
            .first,
      )
      .message!;

  Finder detail() => find.byKey(const Key('device_detail_scroll_view'));

  Finder inDetail(Finder finder) =>
      find.descendant(of: detail(), matching: finder);

  Finder diagnosticsSection() =>
      find.byKey(const Key('device_detail_diagnostics'));

  String fieldValue(WidgetTester tester, String key) => tester
      .widget<SelectableText>(find.byKey(Key('device_detail_field_$key')))
      .data!;

  bool rowOnline(WidgetTester tester, String id) => tester
      .widget<PresenceIndicator>(
        find.descendant(of: tile(id), matching: find.byType(PresenceIndicator)),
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

  Future<void> refreshFromBoard(WidgetTester tester) =>
      tapVisible(tester, find.byKey(const Key('devices_refresh_button')));

  Future<void> refreshFromAppBar(WidgetTester tester) =>
      tapVisible(tester, find.byKey(const Key('console_refresh_button')));

  group('22-25. presence and diagnostics stay apart', () {
    testWidgets('22. ONLINE with diagnostics: row and detail', (tester) async {
      final diagnostics = full();
      devices.devices = [
        buildDevice(appVersion: '1.4.8', diagnostics: diagnostics),
      ];
      await pumpConsole(tester);

      expect(rowOnline(tester, deviceId), isTrue);
      expect(rowTexts(tester, deviceId), [
        '78 %',
        'Cargando',
        'App 1.4.8 (48)',
      ]);
      expect(
        rowTooltip(tester, deviceId),
        contains(
          'Último diagnóstico: '
          '${historyDateTimeLabel(calendar, diagnostics.reportedAt!)}',
        ),
      );

      await openDetail(tester, deviceId);
      expect(inDetail(diagnosticsSection()), findsOneWidget);
      expect(inDetail(find.text('DIAGNÓSTICO ANDROID')), findsOneWidget);
      expect(fieldValue(tester, 'diag_app_version'), '1.4.8 (48)');
      expect(fieldValue(tester, 'diag_build_number'), '48');
      expect(fieldValue(tester, 'diag_battery'), '78 % · Batería suficiente');
      expect(fieldValue(tester, 'diag_charging'), 'Cargando');
      expect(
        fieldValue(tester, 'diag_reported_at'),
        historyDateTimeLabel(calendar, diagnostics.reportedAt!),
      );
      expect(fieldValue(tester, 'diag_age'), 'Reciente');
      expect(
        inDetail(find.textContaining('Coincide con la versión registrada')),
        findsOneWidget,
      );
      // Presence keeps its own place, and the report never claims it.
      expect(find.byKey(const Key('device_detail_presence')), findsOneWidget);
      expect(
        inDetail(find.textContaining('No indica que la tablet esté conectada')),
        findsOneWidget,
      );
    });

    testWidgets('23/F. OFFLINE with diagnostics: the last values, not '
        'presented as current', (tester) async {
      devices.devices = [
        buildDevice(
          isOnline: false,
          diagnostics: full(isCharging: false, battery: 41),
        ),
      ];
      await pumpConsole(tester);

      expect(rowOnline(tester, deviceId), isFalse);
      expect(rowTexts(tester, deviceId), [
        '41 %',
        'No está cargando',
        'App 1.4.8 (48)',
      ]);

      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_battery'), '41 % · Batería intermedia');
      expect(fieldValue(tester, 'diag_charging'), 'No está cargando');
      expect(inDetail(find.text(kNotChargingNote)), findsOneWidget);
      expect(
        inDetail(
          find.textContaining(
            'La tablet está desconectada: son los '
            'últimos valores que publicó.',
          ),
        ),
        findsOneWidget,
      );
      expect(inDetail(find.textContaining('cargador')), findsNothing);
    });

    for (final isOnline in [true, false]) {
      testWidgets('${isOnline ? 24 : 25}/A. ${isOnline ? 'ONLINE' : 'OFFLINE'} '
          'without diagnostics: no line, an informative state', (tester) async {
        devices.devices = [buildDevice(isOnline: isOnline)];
        await pumpConsole(tester);

        expect(rowOnline(tester, deviceId), isOnline);
        expect(rowDiagnostics(deviceId), findsNothing);
        // No line of "No disponible" fields either: the row is as before.
        expect(
          find.descendant(
            of: tile(deviceId),
            matching: find.byType(BatteryLevelIcon),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: tile(deviceId),
            matching: find.textContaining('Batería'),
          ),
          findsNothing,
        );

        await openDetail(tester, deviceId);
        expect(
          find.byKey(const Key('device_detail_diagnostics_none')),
          findsOneWidget,
        );
        expect(inDetail(find.text(kNoDiagnosticsMessage)), findsOneWidget);
        // Nothing invented: no battery, no charging state, no age.
        expect(
          find.byKey(const Key('device_detail_field_diag_battery')),
          findsNothing,
        );
        expect(inDetail(find.byType(BatteryLevelIcon)), findsNothing);
        expect(inDetail(find.textContaining(' %')), findsNothing);
        expect(inDetail(find.text('Cargando')), findsNothing);
        expect(
          find.byKey(const Key('device_detail_diagnostics_hint')),
          findsOneWidget,
        );
      });
    }
  });

  group('7, 14. installed version', () {
    testWidgets('14/D. declared and reported differ: both, told apart, no '
        'error claimed', (tester) async {
      devices.devices = [buildDevice(appVersion: '1.0.0', diagnostics: full())];
      await pumpConsole(tester);
      expect(rowTexts(tester, deviceId), contains('App 1.4.8 (48)'));

      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_app_version'), '1.4.8 (48)');
      expect(fieldValue(tester, 'app_version'), '1.0.0');
      expect(inDetail(find.text('Versión instalada')), findsOneWidget);
      expect(inDetail(find.text('Versión registrada')), findsOneWidget);
      expect(
        inDetail(find.textContaining('Versión registrada: 1.0.0')),
        findsOneWidget,
      );
      expect(
        inDetail(find.textContaining('no indica por sí sola un error')),
        findsOneWidget,
      );
    });

    testWidgets('an unreported version is not filled in with the declared '
        'one', (tester) async {
      devices.devices = [
        buildDevice(
          appVersion: '1.0.0',
          diagnostics: full(version: null, build: null),
        ),
      ];
      await pumpConsole(tester);

      expect(rowTexts(tester, deviceId), ['78 %', 'Cargando']);
      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_app_version'), 'No disponible');
      expect(fieldValue(tester, 'diag_build_number'), 'No disponible');
      expect(fieldValue(tester, 'app_version'), '1.0.0');
      expect(
        inDetail(find.textContaining('(1.0.0) no está verificada')),
        findsOneWidget,
      );
    });
  });

  group('17-21. age of the report', () {
    testWidgets('19. recent: the date, no warning', (tester) async {
      devices.devices = [buildDevice(diagnostics: full())];
      await pumpConsole(tester);

      expect(
        rowTexts(tester, deviceId),
        isNot(contains('Posiblemente desactualizado')),
      );
      expect(
        rowTexts(tester, deviceId),
        isNot(contains('Diagnóstico antiguo')),
      );
      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_age'), 'Reciente');
      expect(inDetail(find.textContaining('no avanza sola')), findsOneWidget);
    });

    testWidgets('20. more than 15 minutes: possibly outdated', (tester) async {
      devices.devices = [
        buildDevice(diagnostics: full(age: const Duration(minutes: 40))),
      ];
      await pumpConsole(tester);

      expect(rowTexts(tester, deviceId).last, 'Posiblemente desactualizado');
      expect(
        rowTooltip(tester, deviceId),
        endsWith('Diagnóstico posiblemente desactualizado'),
      );
      await openDetail(tester, deviceId);
      expect(
        fieldValue(tester, 'diag_age'),
        'Diagnóstico posiblemente desactualizado',
      );
      expect(
        inDetail(find.textContaining('No indica por sí solo una falla')),
        findsOneWidget,
      );
    });

    testWidgets('21/E. more than 24 hours: old, values kept', (tester) async {
      final diagnostics = full(age: const Duration(hours: 30), battery: 12);
      devices.devices = [
        buildDevice(isOnline: false, diagnostics: diagnostics),
      ];
      await pumpConsole(tester);

      expect(rowTexts(tester, deviceId), [
        '12 %',
        'Cargando',
        'App 1.4.8 (48)',
        'Diagnóstico antiguo',
      ]);
      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_age'), 'Diagnóstico antiguo');
      expect(fieldValue(tester, 'diag_battery'), '12 % · Batería baja');
      expect(
        fieldValue(tester, 'diag_reported_at'),
        historyDateTimeLabel(calendar, diagnostics.reportedAt!),
      );
    });

    testWidgets('17. a future reportedAt: the date, no negative age', (
      tester,
    ) async {
      final diagnostics = DeviceDiagnostics(
        batteryLevel: 90,
        reportedAt: DateTime.now().toUtc().add(const Duration(hours: 3)),
      );
      devices.devices = [buildDevice(diagnostics: diagnostics)];
      await pumpConsole(tester);

      expect(rowTexts(tester, deviceId), ['90 %', 'Antigüedad desconocida']);
      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_age'), 'Antigüedad desconocida');
      expect(
        fieldValue(tester, 'diag_reported_at'),
        historyDateTimeLabel(calendar, diagnostics.reportedAt!),
      );
      expect(inDetail(find.textContaining('relojes')), findsOneWidget);
      expect(inDetail(find.textContaining('hace -')), findsNothing);
      expect(inDetail(find.text('Reciente')), findsNothing);
    });

    testWidgets('16. no reportedAt: the readings, without a date', (
      tester,
    ) async {
      devices.devices = [
        buildDevice(diagnostics: const DeviceDiagnostics(batteryLevel: 55)),
      ];
      await pumpConsole(tester);

      expect(rowTexts(tester, deviceId), ['55 %', 'Antigüedad desconocida']);
      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_reported_at'), 'No disponible');
      expect(fieldValue(tester, 'diag_battery'), '55 % · Batería suficiente');
    });
  });

  group('G, 44. partial diagnostics', () {
    testWidgets('only the values received, in the row and the detail', (
      tester,
    ) async {
      devices.devices = [
        buildDevice(
          diagnostics: DeviceDiagnostics(
            batteryLevel: 0,
            reportedAt: ago(const Duration(minutes: 1)),
          ),
        ),
        buildDevice(
          id: deviceB,
          publicId: '384-729-142',
          diagnostics: DeviceDiagnostics(
            appBuildNumber: '48',
            reportedAt: ago(const Duration(minutes: 1)),
          ),
        ),
      ];
      await pumpConsole(tester);

      // 0 % is a level, shown as such.
      expect(rowTexts(tester, deviceId), ['0 %']);
      expect(rowTexts(tester, deviceB), ['App compilación 48']);

      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_battery'), '0 % · Batería baja');
      expect(fieldValue(tester, 'diag_charging'), 'No disponible');
      expect(fieldValue(tester, 'diag_app_version'), 'No disponible');
      expect(fieldValue(tester, 'diag_build_number'), 'No disponible');
    });

    testWidgets('a record with nothing readable: no row line, every field '
        'unavailable', (tester) async {
      devices.devices = [buildDevice(diagnostics: const DeviceDiagnostics())];
      await pumpConsole(tester);

      expect(rowDiagnostics(deviceId), findsNothing);
      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_battery'), 'No disponible');
      expect(fieldValue(tester, 'diag_charging'), 'No disponible');
      expect(fieldValue(tester, 'diag_reported_at'), 'No disponible');
      expect(fieldValue(tester, 'diag_age'), 'Antigüedad desconocida');
    });
  });

  group('26-33. updates through the existing reads', () {
    testWidgets('26/30/C. ACTUALIZAR brings a new battery to the board, with '
        'one GET', (tester) async {
      devices.devices = [buildDevice(diagnostics: full(battery: 78))];
      await pumpConsole(tester);
      final loads = devices.loadCount;

      // Published by the tablet: no event, nothing read until asked.
      devices.devices = [
        buildDevice(diagnostics: full(battery: 64, isCharging: false)),
      ];
      await tester.pump(const Duration(seconds: 30));
      await settleUi(tester);
      expect(devices.loadCount, loads);
      expect(rowTexts(tester, deviceId).first, '78 %');

      await refreshFromBoard(tester);
      expect(devices.loadCount, loads + 1);
      expect(rowTexts(tester, deviceId).take(2), ['64 %', 'No está cargando']);
      expect(devices.loadDeviceCount, 0);
    });

    testWidgets('27/30. the detail follows the reload of the app bar and of '
        'a presence event', (tester) async {
      devices.devices = [buildDevice(diagnostics: full(battery: 78))];
      await pumpConsole(tester);
      await openDetail(tester, deviceId);
      final loads = devices.loadCount;
      final historyReads = history.requests.length;

      devices.devices = [buildDevice(diagnostics: full(battery: 70))];
      await refreshFromAppBar(tester);
      expect(devices.loadCount, loads + 1);
      expect(fieldValue(tester, 'diag_battery'), '70 % · Batería suficiente');

      devices.devices = [
        buildDevice(isOnline: false, diagnostics: full(battery: 69)),
      ];
      await presenceChanged(tester, deviceId);
      expect(devices.loadCount, loads + 2);
      expect(fieldValue(tester, 'diag_battery'), '69 % · Batería suficiente');
      expect(
        inDetail(find.textContaining('La tablet está desconectada')),
        findsOneWidget,
      );
      // Diagnostics never re-read the history of the device.
      expect(history.requests, hasLength(historyReads));
      expect(devices.loadDeviceCount, 0);

      await backToPanel(tester);
      expect(rowTexts(tester, deviceId).first, '69 %');
    });

    testWidgets('28. switching devices: only the open one\'s diagnostics', (
      tester,
    ) async {
      devices.devices = [
        buildDevice(diagnostics: full(battery: 78, version: '1.4.8')),
        buildDevice(
          id: deviceB,
          name: 'Bodega Norte',
          publicId: '384-729-142',
          isOnline: false,
        ),
      ];
      await pumpConsole(tester);

      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_battery'), contains('78'));
      await backToPanel(tester);
      await openDetail(tester, deviceB);

      expect(
        find.byKey(const Key('device_detail_diagnostics_none')),
        findsOneWidget,
      );
      expect(inDetail(find.textContaining('78')), findsNothing);
      expect(inDetail(find.textContaining('1.4.8')), findsNothing);

      // A new report of A while B is open changes nothing in B.
      devices.devices = [
        buildDevice(diagnostics: full(battery: 15)),
        devices.devices[1],
      ];
      await presenceChanged(tester, deviceId);
      expect(inDetail(find.textContaining('15')), findsNothing);
      expect(
        find.byKey(const Key('device_detail_diagnostics_none')),
        findsOneWidget,
      );

      await backToPanel(tester);
      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_battery'), '15 % · Batería baja');
    });

    testWidgets('29. an older GET answering last cannot win', (tester) async {
      devices.devices = [buildDevice(diagnostics: full(battery: 50))];
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      // A GET leaves with the old battery and stays in flight.
      final gate = Completer<void>();
      devices.loadGate = gate.future;
      devices.devices = [buildDevice(diagnostics: full(battery: 45))];
      realtime.emitDevicePresenceUpdated(deviceId);
      await settleUi(tester);

      // A newer report, asked for while that GET is still out.
      devices
        ..devices = [buildDevice(diagnostics: full(battery: 30))]
        ..loadGate = null;
      await refreshFromAppBar(tester);

      gate.complete();
      await settleUi(tester);

      expect(devices.loadCount, 3);
      expect(fieldValue(tester, 'diag_battery'), '30 % · Batería intermedia');
      await backToPanel(tester);
      expect(rowTexts(tester, deviceId).first, '30 %');
    });

    for (final (number, failure) in [
      ('31/H. a network error', const NetworkFailure()),
      ('32. a timeout', const TimeoutFailure()),
    ]) {
      testWidgets('$number keeps the last diagnostics and says so', (
        tester,
      ) async {
        devices.devices = [buildDevice(diagnostics: full(battery: 78))];
        await pumpConsole(tester);
        await openDetail(tester, deviceId);

        devices
          ..failure = failure
          ..devices = [buildDevice(diagnostics: full(battery: 20))];
        await refreshFromAppBar(tester);

        expect(
          find.byKey(const Key('device_detail_refresh_failure')),
          findsOneWidget,
        );
        expect(fieldValue(tester, 'diag_battery'), '78 % · Batería suficiente');
        await backToPanel(tester);
        expect(
          find.byKey(const Key('device_board_refresh_error')),
          findsOneWidget,
        );
        expect(rowTexts(tester, deviceId).first, '78 %');
        // The session is not touched by it.
        expect(find.byKey(const Key('device_board_section')), findsOneWidget);

        devices.failure = null;
        await refreshFromBoard(tester);
        expect(
          find.byKey(const Key('device_board_refresh_error')),
          findsNothing,
        );
        expect(rowTexts(tester, deviceId).first, '20 %');
      });
    }

    testWidgets('33. the detail adds no request; idle reads nothing', (
      tester,
    ) async {
      devices.devices = [buildDevice(diagnostics: full())];
      await pumpConsole(tester);
      expect(devices.loadCount, 1);
      expect(supportRequests.loadCount, 1);

      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_battery'), isNotEmpty);
      await tester.pump(const Duration(seconds: 30));
      await settleUi(tester);

      expect(devices.loadCount, 1);
      expect(devices.loadDeviceCount, 0);
      expect(supportRequests.loadCount, 1);
      expect(history.requests, hasLength(1));
    });
  });

  group('35-38, 43, L. what was there stays as it was', () {
    void twoDevicesWithRequests({
      required DeviceDiagnostics? onlineDiagnostics,
      required DeviceDiagnostics? offlineDiagnostics,
    }) {
      devices.devices = [
        buildDevice(name: 'Tablet Tolva', diagnostics: onlineDiagnostics),
        buildDevice(
          id: deviceB,
          name: 'Bodega Norte',
          publicId: '384-729-142',
          isOnline: false,
          diagnostics: offlineDiagnostics,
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

    final variants = <String, (DeviceDiagnostics?, DeviceDiagnostics?)>{
      'no diagnostics': (null, null),
      'low and old online, full and recent offline': (
        DeviceDiagnostics(
          batteryLevel: 3,
          isCharging: false,
          reportedAt: DateTime.utc(2026, 1, 1),
        ),
        DeviceDiagnostics(
          appVersion: '9.9.9',
          batteryLevel: 100,
          isCharging: true,
          reportedAt: DateTime.now().toUtc(),
        ),
      ),
    };

    for (final MapEntry(key: name, value: (online, offline))
        in variants.entries) {
      testWidgets('35/43/L. actions follow isOnline and the request, never '
          'diagnostics ($name)', (tester) async {
        twoDevicesWithRequests(
          onlineDiagnostics: online,
          offlineDiagnostics: offline,
        );
        await pumpConsole(tester);

        final takeA = find.byKey(
          const ValueKey('board_assign_button_$requestId'),
        );
        final takeB = find.byKey(
          const ValueKey('board_assign_button_$requestB'),
        );
        expect(tester.widget<FilledButton>(takeA).onPressed, isNotNull);
        expect(tester.widget<FilledButton>(takeB).onPressed, isNull);

        await openDetail(tester, deviceB);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey('detail_assign_button_$requestB')),
              )
              .onPressed,
          isNull,
        );
        await backToPanel(tester);

        await tapVisible(tester, takeA);
        expect(supportRequests.assignedIds, [requestId]);
      });
    }

    testWidgets('36/I. history, then the board: the state and the actions '
        'are kept', (tester) async {
      twoDevicesWithRequests(
        onlineDiagnostics: full(battery: 66),
        offlineDiagnostics: null,
      );
      await pumpConsole(tester);
      await tester.enterText(
        find.byKey(const Key('device_search_field')),
        'tolva',
      );
      await settleUi(tester);

      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_battery'), contains('66'));
      await tapVisible(
        tester,
        find.byKey(const Key('device_history_open_full')),
      );
      expect(find.byKey(const Key('history_section')), findsOneWidget);
      expect(find.byKey(const Key('device_detail_diagnostics')), findsNothing);

      await tester.tap(find.byKey(const Key('console_nav_panel')));
      await settleUi(tester);
      // Back on the panel with the detail still open, as it was left.
      expect(fieldValue(tester, 'diag_battery'), contains('66'));
      await backToPanel(tester);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('device_search_field')))
            .controller!
            .text,
        'tolva',
      );
      expect(rowTexts(tester, deviceId).first, '66 %');
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('board_assign_button_$requestId')),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('37. search as before; diagnostics are not a search field', (
      tester,
    ) async {
      twoDevicesWithRequests(
        onlineDiagnostics: full(version: '7.7.7'),
        offlineDiagnostics: full(battery: 33),
      );
      await pumpConsole(tester);

      await tester.enterText(
        find.byKey(const Key('device_search_field')),
        '384',
      );
      await settleUi(tester);
      expect(tile(deviceB), findsOneWidget);
      expect(tile(deviceId), findsNothing);

      for (final text in ['7.7.7', '33 %', 'Cargando']) {
        await tester.enterText(
          find.byKey(const Key('device_search_field')),
          text,
        );
        await settleUi(tester);
        expect(
          find.byKey(const Key('device_board_no_results')),
          findsOneWidget,
          reason: text,
        );
      }
    });

    testWidgets('38. filters count presence, not battery or age', (
      tester,
    ) async {
      twoDevicesWithRequests(
        onlineDiagnostics: full(age: const Duration(days: 3)),
        offlineDiagnostics: full(),
      );
      await pumpConsole(tester);

      expect(find.text('Conectados (1)'), findsOneWidget);
      expect(find.text('Desconectados (1)'), findsOneWidget);
      await tapVisible(tester, find.byKey(const Key('device_filter_offline')));
      expect(tile(deviceB), findsOneWidget);
      expect(tile(deviceId), findsNothing);
      await tapVisible(tester, find.byKey(const Key('device_filter_online')));
      expect(tile(deviceId), findsOneWidget);
      expect(tile(deviceB), findsNothing);
    });
  });

  group('39-40, J. responsive', () {
    Device longDevice() => buildDevice(
      name:
          'Tablet con un nombre larguísimo que no cabe en ninguna línea de '
          'la fila',
      isOnline: false,
      diagnostics: full(
        age: const Duration(hours: 30),
        battery: 9,
        isCharging: false,
        version: '2026.12 beta con un nombre de versión bastante largo',
        build: '1.4.0-beta.2+7',
      ),
    );

    for (final size in const [
      Size(1920, 1080),
      Size(1000, 900),
      Size(420, 900),
    ]) {
      testWidgets('nothing overflows at ${size.width.toInt()} px', (
        tester,
      ) async {
        devices.devices = [
          longDevice(),
          buildDevice(
            id: deviceB,
            publicId: '384-729-142',
            diagnostics: full(),
          ),
        ];
        supportRequests.requests = [buildSupportRequest(onDevice: deviceB)];
        await pumpConsole(tester, size: size);

        expect(tester.takeException(), isNull);
        expect(rowTexts(tester, deviceId).first, '9 %');
        expect(rowTexts(tester, deviceB).first, '78 %');

        await openDetail(tester, deviceId);
        expect(tester.takeException(), isNull);
        expect(fieldValue(tester, 'diag_battery'), '9 % · Batería baja');
        expect(fieldValue(tester, 'diag_age'), 'Diagnóstico antiguo');
      });
    }

    testWidgets('39. desktop: under the presence, the row does not grow', (
      tester,
    ) async {
      devices.devices = [
        buildDevice(diagnostics: full()),
        buildDevice(id: deviceB, publicId: '384-729-142'),
      ];
      await pumpConsole(tester, size: const Size(1920, 1080));

      final presence = tester.getRect(
        find.descendant(
          of: tile(deviceId),
          matching: find.byType(PresenceIndicator),
        ),
      );
      final summary = tester.getRect(rowDiagnostics(deviceId));
      expect(summary.top, greaterThan(presence.bottom - 1));
      expect((summary.left - presence.left).abs(), lessThan(1));
      // Same height as a row without diagnostics.
      expect(
        tester.getSize(tile(deviceId)).height,
        tester.getSize(tile(deviceB)).height,
      );
    });

    testWidgets('40. narrow: last, after the action', (tester) async {
      devices.devices = [buildDevice(diagnostics: full())];
      supportRequests.requests = [buildSupportRequest()];
      await pumpConsole(tester, size: const Size(420, 900));

      final action = tester.getRect(
        find.byKey(const ValueKey('board_assign_button_$requestId')),
      );
      final presence = tester.getRect(
        find.descendant(
          of: tile(deviceId),
          matching: find.byType(PresenceIndicator),
        ),
      );
      final summary = tester.getRect(rowDiagnostics(deviceId));
      expect(presence.bottom, lessThan(action.top));
      expect(summary.top, greaterThan(action.bottom - 1));
    });

    testWidgets('40. narrow without an action: beside the detail button, the '
        'row does not grow', (tester) async {
      devices.devices = [
        buildDevice(diagnostics: full()),
        buildDevice(id: deviceB, publicId: '384-729-142'),
      ];
      await pumpConsole(tester, size: const Size(420, 900));

      final detailButton = tester.getRect(
        find.byKey(const ValueKey('device_open_detail_$deviceId')),
      );
      final summary = tester.getRect(rowDiagnostics(deviceId));
      expect(summary.right, lessThanOrEqualTo(detailButton.left + 1));
      expect(summary.center.dy, greaterThan(detailButton.top));
      expect(summary.center.dy, lessThan(detailButton.bottom));
      expect(
        tester.getSize(tile(deviceId)).height,
        tester.getSize(tile(deviceB)).height,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('41, 45. accessibility and read-only', () {
    testWidgets('41. the percentage is text, the band is words, the row '
        'reads it out', (tester) async {
      final handle = tester.ensureSemantics();
      devices.devices = [
        buildDevice(
          diagnostics: full(battery: 12, age: const Duration(hours: 30)),
        ),
      ];
      await pumpConsole(tester);

      expect(
        find.bySemanticsLabel(
          RegExp(
            r'batería 12 % \(baja\), cargando, '
            r'app 1\.4\.8 \(48\), diagnóstico antiguo',
          ),
        ),
        findsOneWidget,
      );
      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'diag_battery'), '12 % · Batería baja');
      expect(
        find.byKey(const Key('device_detail_battery_icon')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('45. nothing of the diagnostics can be edited', (tester) async {
      devices.devices = [buildDevice(diagnostics: full())];
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      // Values are selectable for copying, never writable.
      expect(
        find.descendant(
          of: diagnosticsSection(),
          matching: find.byType(TextField),
        ),
        findsNothing,
      );
      final editables = tester.widgetList<EditableText>(
        find.descendant(
          of: diagnosticsSection(),
          matching: find.byType(EditableText),
        ),
      );
      expect(editables, isNotEmpty);
      expect(editables.every((editable) => editable.readOnly), isTrue);
      expect(
        find.descendant(
          of: diagnosticsSection(),
          matching: find.byWidgetPredicate(
            (widget) => widget is ButtonStyleButton || widget is IconButton,
          ),
        ),
        findsNothing,
      );
    });
  });

  group('42, K. a backend without diagnostics', () {
    testWidgets('rows, presence and actions as before; the detail says the '
        'server has none', (tester) async {
      devices.devices = [
        buildDevice(appVersion: '1.0.0'),
        buildDevice(id: deviceB, publicId: '384-729-142', isOnline: false),
      ];
      await pumpConsole(tester);

      expect(rowDiagnostics(deviceId), findsNothing);
      expect(rowDiagnostics(deviceB), findsNothing);
      expect(find.text('2 registrados · 1 conectado'), findsOneWidget);

      await openDetail(tester, deviceId);
      expect(
        find.byKey(const Key('device_detail_diagnostics_none')),
        findsOneWidget,
      );
      expect(fieldValue(tester, 'app_version'), '1.0.0');
    });
  });
}
