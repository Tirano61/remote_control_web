import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/composition_root.dart';
import 'package:remote_control_web/app/console/device_board/device_board_cubit.dart';
import 'package:remote_control_web/app/console/device_board/widgets/device_board_section.dart';
import 'package:remote_control_web/app/console/device_board/widgets/device_board_tile.dart';
import 'package:remote_control_web/app/remote_control_app.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/presentation/widgets/presence_indicator.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/devices/domain/entities/device_diagnostics.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_ended_by.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/signaling/data/technician_signaling_client_impl.dart';
import 'package:remote_control_web/features/support/domain/entities/support_request_status.dart';

import '../../support/auth_test_doubles.dart';
import '../../support/console_test_doubles.dart';
import '../../support/device_administration_test_doubles.dart';
import '../../support/device_applications_test_doubles.dart';
import '../../support/ice_configuration_test_doubles.dart';
import '../../support/realtime_test_doubles.dart';
import '../../support/history_test_doubles.dart';
import '../../support/remote_session_test_doubles.dart';
import '../../support/user_administration_test_doubles.dart';
import '../../support/webrtc_test_doubles.dart';

const String deviceB = '660e8400-e29b-41d4-a716-446655440001';
const String deviceC = '770e8400-e29b-41d4-a716-446655440002';
const String otherTechnicianId = '99999999-8888-7777-6666-555555555555';

/// WEB Prompt 29: the device board and the activity summary of the console.
void main() {
  late FakeAuthRemoteDataSource auth;
  late InMemoryUserTokenStorage storage;
  late FakeDeviceRepository devices;
  late FakeSupportRequestRepository supportRequests;
  late FakeRemoteSessionRepository remoteSessions;
  late FakeTechnicianRealtimeClient realtime;

  setUp(() {
    auth = FakeAuthRemoteDataSource()..checkStatusResponse = technicianSession;
    storage = InMemoryUserTokenStorage()..token = 'stored-user-jwt';
    devices = FakeDeviceRepository();
    supportRequests = FakeSupportRequestRepository();
    remoteSessions = FakeRemoteSessionRepository();
    realtime = FakeTechnicianRealtimeClient();
  });

  /// Advances the UI without waiting for it to become still: a CONNECTING
  /// session shows a progress indicator forever.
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
          remoteSessionRepository: remoteSessions,
          remoteSessionHistoryRepository: FakeRemoteSessionHistoryRepository(),
          pendingRemoteSessionCloseStore:
              InMemoryPendingRemoteSessionCloseStore(),
          technicianRealtimeClient: realtime,
          technicianSignalingClient: TechnicianSignalingClientImpl(
            transport: realtime,
          ),
          webRtcPeerClient: FakeWebRtcPeerClient(),
          iceConfigurationRepository: FakeIceConfigurationRepository(),
          remoteVideoRendererFactory: FakeRemoteVideoRendererFactory().create,
        ),
      ),
    );
    await settleUi(tester);
    realtime.emitConnected();
    await settleUi(tester);
  }

  Finder tile(String id) => find.byKey(ValueKey('device_board_tile_$id'));

  Finder inTile(String id, Finder finder) =>
      find.descendant(of: tile(id), matching: finder);

  Finder board() => find.byType(DeviceBoardSection);

  Finder inBoard(Finder finder) =>
      find.descendant(of: board(), matching: finder);

  String summaryValue(WidgetTester tester, String id) =>
      tester.widget<Text>(find.byKey(Key('${id}_value'))).data!;

  bool tileOnline(WidgetTester tester, String id) => tester
      .widget<PresenceIndicator>(inTile(id, find.byType(PresenceIndicator)))
      .isOnline;

  List<String> visibleTiles(WidgetTester tester) => tester
      .widgetList<Container>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Container &&
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith(
                'device_board_tile_',
              ),
        ),
      )
      .map(
        (widget) => (widget.key! as ValueKey<String>).value.substring(
          'device_board_tile_'.length,
        ),
      )
      .toList();

  Future<void> typeSearch(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('device_search_field')), text);
    await settleUi(tester);
  }

  Future<void> pickFilter(WidgetTester tester, String name) async {
    await tester.tap(find.byKey(Key('device_filter_$name')));
    await settleUi(tester);
  }

  bool filterSelected(WidgetTester tester, String name) => tester
      .widget<ChoiceChip>(find.byKey(Key('device_filter_$name')))
      .selected;

  /// A: online, asking for help. B: offline. C: online, nothing going on.
  void threeDevices() {
    devices.devices = [
      buildDevice(name: 'Tablet Tolva', publicId: '132-491-092'),
      buildDevice(
        id: deviceB,
        name: 'Bodega Norte',
        publicId: '384-729-142',
        manufacturer: 'Samsung',
        model: 'SM-X210',
        isOnline: false,
      ),
      buildDevice(
        id: deviceC,
        name: 'Recepción',
        publicId: '555-000-111',
        manufacturer: 'Lenovo',
        model: 'TB-X606',
      ),
    ];
    supportRequests.requests = [buildSupportRequest()];
  }

  void acceptedByMe() {
    devices.devices = [buildDevice()];
    supportRequests.requests = [
      buildSupportRequest(
        status: SupportRequestStatus.accepted,
        technician: technicianId,
        assignedAt: DateTime.utc(2026, 3, 11, 9, 31),
        respondedAt: DateTime.utc(2026, 3, 11, 9, 32),
      ),
    ];
  }

  void activeAssistance() {
    acceptedByMe();
    remoteSessions.current = buildRemoteSession(
      status: RemoteSessionStatus.active,
      connectedAt: DateTime.utc(2026, 3, 11, 9, 34),
    );
  }

  group('1-3. initial list, ONLINE and OFFLINE', () {
    testWidgets('every device, its presence, and the summary', (tester) async {
      threeDevices();

      await pumpConsole(tester);

      expect(visibleTiles(tester), [deviceId, deviceB, deviceC]);
      expect(find.text('3 registrados · 2 conectados'), findsOneWidget);
      expect(summaryValue(tester, 'summary_online'), '2');
      expect(summaryValue(tester, 'summary_offline'), '1');
      expect(summaryValue(tester, 'summary_pending'), '1');
      expect(summaryValue(tester, 'summary_assistance'), '0');
      // One GET each: the board and the summary make no request of their own.
      expect(devices.loadCount, 1);
      expect(supportRequests.loadCount, 1);
    });

    testWidgets('ONLINE is shown as such and grants no action by itself', (
      tester,
    ) async {
      threeDevices();
      await pumpConsole(tester);

      expect(tileOnline(tester, deviceC), isTrue);
      expect(inTile(deviceC, find.text('Online')), findsOneWidget);
      // Connected, but nobody asked for help: nothing to start from here.
      expect(inTile(deviceC, find.byType(FilledButton)), findsNothing);
      expect(inTile(deviceC, find.byType(OutlinedButton)), findsNothing);
      expect(inTile(deviceC, find.text('INICIAR ASISTENCIA')), findsNothing);
    });

    testWidgets('OFFLINE is shown as such', (tester) async {
      threeDevices();
      await pumpConsole(tester);

      expect(tileOnline(tester, deviceB), isFalse);
      expect(inTile(deviceB, find.text('Offline')), findsOneWidget);
    });

    testWidgets('a WAITING request on an OFFLINE device cannot be taken', (
      tester,
    ) async {
      devices.devices = [buildDevice(isOnline: false)];
      supportRequests.requests = [buildSupportRequest(isDeviceOnline: false)];
      await pumpConsole(tester);

      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('board_assign_button_$requestId')),
      );
      expect(button.onPressed, isNull);
      expect(
        inTile(deviceId, find.textContaining('Desconectado: la solicitud')),
        findsOneWidget,
      );
    });

    testWidgets('a request held by another technician is not an assistance', (
      tester,
    ) async {
      devices.devices = [buildDevice()];
      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.accepted,
          technician: otherTechnicianId,
        ),
      ];
      await pumpConsole(tester);

      expect(inTile(deviceId, find.text('CON OTRO TÉCNICO')), findsOneWidget);
      expect(inTile(deviceId, find.text('EN ASISTENCIA')), findsNothing);
      expect(inTile(deviceId, find.byType(FilledButton)), findsNothing);
      expect(summaryValue(tester, 'summary_assistance'), '0');
    });
  });

  group('4. live session', () {
    testWidgets('an ACTIVE session of this technician is EN ASISTENCIA', (
      tester,
    ) async {
      activeAssistance();
      await pumpConsole(tester);

      expect(inTile(deviceId, find.text('EN ASISTENCIA')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('board_view_assistance_$deviceId')),
        findsOneWidget,
      );
      // An open session is never offered a second start.
      expect(inTile(deviceId, find.text('INICIAR ASISTENCIA')), findsNothing);
      expect(summaryValue(tester, 'summary_assistance'), '1');
    });

    testWidgets('a CONNECTING session is not called EN ASISTENCIA', (
      tester,
    ) async {
      acceptedByMe();
      remoteSessions.current = buildRemoteSession();
      await pumpConsole(tester);

      expect(inTile(deviceId, find.text('CONECTANDO')), findsOneWidget);
      expect(inTile(deviceId, find.text('EN ASISTENCIA')), findsNothing);
      expect(summaryValue(tester, 'summary_assistance'), '1');
    });

    testWidgets('a session the server cannot confirm is said to be so', (
      tester,
    ) async {
      activeAssistance();
      remoteSessions.currentFailureAfterFirstRead = const NetworkFailure();
      await pumpConsole(tester);
      expect(inTile(deviceId, find.text('EN ASISTENCIA')), findsOneWidget);

      // A reconnection re-reads the session, and that read fails.
      realtime.emitReconnecting();
      await settleUi(tester);
      realtime.emitConnected();
      await settleUi(tester);

      expect(inTile(deviceId, find.text('EN ASISTENCIA')), findsNothing);
      expect(inTile(deviceId, find.text('SIN CONFIRMAR')), findsOneWidget);
    });
  });

  group('5-8. search, filters and empty states', () {
    testWidgets('5. search by name, publicId and model', (tester) async {
      threeDevices();
      await pumpConsole(tester);

      await typeSearch(tester, 'bodega');
      expect(visibleTiles(tester), [deviceB]);
      expect(find.text('Mostrando 1 de 3 dispositivos'), findsOneWidget);

      await typeSearch(tester, '555000');
      expect(visibleTiles(tester), [deviceC]);

      await typeSearch(tester, 'sm-x210');
      expect(visibleTiles(tester), [deviceB]);

      await tester.tap(find.byKey(const Key('device_search_clear')));
      await settleUi(tester);
      expect(visibleTiles(tester), [deviceId, deviceB, deviceC]);
      expect(find.byKey(const Key('device_board_showing')), findsNothing);
    });

    testWidgets('6. filters with their counts', (tester) async {
      threeDevices();
      await pumpConsole(tester);

      expect(find.text('Todos (3)'), findsOneWidget);
      expect(find.text('Conectados (2)'), findsOneWidget);
      expect(find.text('Desconectados (1)'), findsOneWidget);
      expect(find.text('En asistencia (0)'), findsOneWidget);
      expect(filterSelected(tester, 'all'), isTrue);

      await pickFilter(tester, 'online');
      expect(visibleTiles(tester), [deviceId, deviceC]);
      expect(filterSelected(tester, 'online'), isTrue);

      await pickFilter(tester, 'offline');
      expect(visibleTiles(tester), [deviceB]);

      await pickFilter(tester, 'inAssistance');
      expect(visibleTiles(tester), isEmpty);
      expect(find.byKey(const Key('device_board_no_results')), findsOneWidget);
    });

    testWidgets('6. En asistencia keeps the device of the open session', (
      tester,
    ) async {
      activeAssistance();
      devices.devices = [
        buildDevice(),
        buildDevice(id: deviceB, publicId: '384-729-142', name: 'Otra'),
      ];
      await pumpConsole(tester);

      await pickFilter(tester, 'inAssistance');

      expect(visibleTiles(tester), [deviceId]);
      expect(find.text('En asistencia (1)'), findsOneWidget);
    });

    testWidgets('7. search and filter combine; LIMPIAR FILTROS resets both', (
      tester,
    ) async {
      threeDevices();
      await pumpConsole(tester);

      await typeSearch(tester, 'Recep');
      expect(find.text('Conectados (1)'), findsOneWidget);
      expect(find.text('Desconectados (0)'), findsOneWidget);
      await pickFilter(tester, 'offline');

      expect(visibleTiles(tester), isEmpty);
      expect(
        find.text('Ningún dispositivo coincide con la búsqueda y el filtro.'),
        findsOneWidget,
      );

      await pickFilter(tester, 'online');
      expect(visibleTiles(tester), [deviceC]);

      await pickFilter(tester, 'offline');
      await tester.tap(find.byKey(const Key('device_board_clear_query')));
      await settleUi(tester);

      expect(visibleTiles(tester), [deviceId, deviceB, deviceC]);
      expect(filterSelected(tester, 'all'), isTrue);
      final field = tester.widget<TextField>(
        find.byKey(const Key('device_search_field')),
      );
      expect(field.controller!.text, isEmpty);
    });

    testWidgets('8. no device at all', (tester) async {
      await pumpConsole(tester);

      expect(find.byKey(const Key('device_board_empty')), findsOneWidget);
      expect(
        find.text('Todavía no hay dispositivos registrados.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('device_search_field')), findsNothing);
      expect(summaryValue(tester, 'summary_online'), '0');
      expect(summaryValue(tester, 'summary_offline'), '0');
      expect(summaryValue(tester, 'summary_pending'), '0');
    });
  });

  group('9-10. REST errors and retry', () {
    testWidgets('9. a failed GET /devices claims no figure', (tester) async {
      devices.failure = const NetworkFailure();
      supportRequests.requests = [buildSupportRequest()];
      await pumpConsole(tester);

      expect(
        inBoard(find.textContaining('No se pudieron cargar los dispositivos')),
        findsOneWidget,
      );
      expect(summaryValue(tester, 'summary_online'), '—');
      expect(summaryValue(tester, 'summary_offline'), '—');
      // The queue was read: that figure stands.
      expect(summaryValue(tester, 'summary_pending'), '1');
      // A failed load never ends the session.
      expect(find.byType(LoginPage), findsNothing);
    });

    testWidgets('9. a failed queue leaves its figure out', (tester) async {
      devices.devices = [buildDevice()];
      supportRequests.loadFailure = const NetworkFailure();
      await pumpConsole(tester);

      expect(tile(deviceId), findsOneWidget);
      expect(summaryValue(tester, 'summary_pending'), '—');
      // Nothing is guessed about the assistance of the device.
      expect(
        find.byKey(const ValueKey('device_assistance_badge_$deviceId')),
        findsNothing,
      );
    });

    testWidgets('9. a failed refresh keeps the rows and says so', (
      tester,
    ) async {
      devices
        ..devices = [buildDevice()]
        ..failureAfterFirstLoad = const NetworkFailure();
      await pumpConsole(tester);

      await tester.tap(find.byKey(const Key('devices_refresh_button')));
      await settleUi(tester);

      expect(tile(deviceId), findsOneWidget);
      expect(
        find.byKey(const Key('device_board_refresh_error')),
        findsOneWidget,
      );
      expect(find.text('Puede estar desactualizado'), findsNWidgets(2));
    });

    testWidgets('10. REINTENTAR loads the board', (tester) async {
      devices.failure = const NetworkFailure();
      await pumpConsole(tester);
      final before = devices.loadCount;

      devices
        ..failure = null
        ..devices = [buildDevice()];
      await tester.tap(
        inBoard(find.widgetWithText(FilledButton, 'REINTENTAR')),
      );
      await settleUi(tester);

      expect(devices.loadCount, before + 1);
      expect(tile(deviceId), findsOneWidget);
      expect(summaryValue(tester, 'summary_online'), '1');
    });
  });

  group('11-12. realtime', () {
    testWidgets('12. device:presence-updated moves the row and the figures', (
      tester,
    ) async {
      devices.devices = [buildDevice(isOnline: false)];
      await pumpConsole(tester);
      await pickFilter(tester, 'offline');
      expect(visibleTiles(tester), [deviceId]);

      devices.devices = [buildDevice(isOnline: true)];
      realtime.emitDevicePresenceUpdated(deviceId);
      await settleUi(tester);

      // It left the offline filter, and the figures followed.
      expect(visibleTiles(tester), isEmpty);
      expect(find.text('Conectados (1)'), findsOneWidget);
      expect(summaryValue(tester, 'summary_online'), '1');
      expect(summaryValue(tester, 'summary_offline'), '0');

      await pickFilter(tester, 'all');
      expect(tileOnline(tester, deviceId), isTrue);
    });

    testWidgets('a request entering and leaving the queue', (tester) async {
      devices.devices = [buildDevice()];
      await pumpConsole(tester);
      expect(summaryValue(tester, 'summary_pending'), '0');

      supportRequests.requests = [buildSupportRequest()];
      realtime.emitSupportRequestQueueUpdated(requestId);
      await settleUi(tester);
      expect(
        inTile(deviceId, find.text('SOLICITA ASISTENCIA')),
        findsOneWidget,
      );
      expect(summaryValue(tester, 'summary_pending'), '1');

      // The tablet cancels it.
      supportRequests.requests = [
        buildSupportRequest(status: SupportRequestStatus.cancelled),
      ];
      realtime.emitSupportRequestQueueUpdated(requestId);
      await settleUi(tester);
      expect(inTile(deviceId, find.text('SOLICITA ASISTENCIA')), findsNothing);
      expect(
        find.byKey(const ValueKey('board_assign_button_$requestId')),
        findsNothing,
      );
      expect(summaryValue(tester, 'summary_pending'), '0');
    });

    testWidgets('11. a reconnection reconciles everything missed', (
      tester,
    ) async {
      activeAssistance();
      devices.devices = [
        buildDevice(),
        buildDevice(id: deviceB, publicId: '384-729-142', isOnline: false),
      ];
      await pumpConsole(tester);
      expect(inTile(deviceId, find.text('EN ASISTENCIA')), findsOneWidget);

      realtime.emitReconnecting();
      await settleUi(tester);
      // Meanwhile: B came online, the session was closed by the system and
      // its request completed. No event reached this console.
      devices.devices = [
        buildDevice(),
        buildDevice(id: deviceB, publicId: '384-729-142', isOnline: true),
      ];
      remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);
      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.completed,
          technician: technicianId,
        ),
      ];
      realtime.emitConnected();
      await settleUi(tester);

      expect(tileOnline(tester, deviceB), isTrue);
      expect(inTile(deviceId, find.text('EN ASISTENCIA')), findsNothing);
      expect(summaryValue(tester, 'summary_online'), '2');
      expect(summaryValue(tester, 'summary_assistance'), '0');
    });
  });

  group('13-16. assistances', () {
    testWidgets('TOMAR SOLICITUD from the board is the existing assignment', (
      tester,
    ) async {
      devices.devices = [buildDevice()];
      supportRequests.requests = [buildSupportRequest()];
      await pumpConsole(tester);

      await tester.tap(
        find.byKey(const ValueKey('board_assign_button_$requestId')),
      );
      await settleUi(tester);

      expect(supportRequests.assignedIds, [requestId]);
      expect(
        inTile(deviceId, find.text('ESPERANDO AL USUARIO')),
        findsOneWidget,
      );
      // No way to start anything until the user accepts on the tablet.
      expect(inTile(deviceId, find.text('INICIAR ASISTENCIA')), findsNothing);
    });

    testWidgets('13. INICIAR ASISTENCIA from the board, once accepted', (
      tester,
    ) async {
      acceptedByMe();
      await pumpConsole(tester);
      expect(inTile(deviceId, find.text('AUTORIZADA')), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('board_start_assistance_$requestId')),
      );
      await settleUi(tester);

      expect(remoteSessions.createdSupportRequestIds, [requestId]);
      expect(inTile(deviceId, find.text('CONECTANDO')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('board_view_assistance_$deviceId')),
        findsOneWidget,
      );
      expect(find.text('INICIAR ASISTENCIA'), findsNothing);
      expect(summaryValue(tester, 'summary_assistance'), '1');
    });

    testWidgets('a second accepted request waits for the open assistance', (
      tester,
    ) async {
      activeAssistance();
      devices.devices = [
        buildDevice(),
        buildDevice(id: deviceB, publicId: '384-729-142', name: 'Otra'),
      ];
      supportRequests.requests = [
        ...supportRequests.requests,
        buildSupportRequest(
          id: 'second-request',
          onDevice: deviceB,
          status: SupportRequestStatus.accepted,
          technician: technicianId,
        ),
      ];
      await pumpConsole(tester);

      expect(inTile(deviceB, find.text('AUTORIZADA')), findsOneWidget);
      expect(inTile(deviceB, find.text('INICIAR ASISTENCIA')), findsNothing);
      expect(
        inTile(deviceB, find.textContaining('Finaliza tu asistencia actual')),
        findsOneWidget,
      );
    });

    testWidgets('14. a SYSTEM close leaves nothing controllable', (
      tester,
    ) async {
      activeAssistance();
      await pumpConsole(tester);
      expect(inTile(deviceId, find.text('EN ASISTENCIA')), findsOneWidget);

      remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);
      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.completed,
          technician: technicianId,
        ),
      ];
      realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
      await settleUi(tester);

      expect(inTile(deviceId, find.text('EN ASISTENCIA')), findsNothing);
      expect(
        find.byKey(const ValueKey('board_view_assistance_$deviceId')),
        findsNothing,
      );
      expect(find.text('INICIAR ASISTENCIA'), findsNothing);
      expect(summaryValue(tester, 'summary_assistance'), '0');
    });

    testWidgets('15. FINALIZAR takes the device out of assistance at once', (
      tester,
    ) async {
      activeAssistance();
      await pumpConsole(tester);
      final gate = Completer<void>();
      remoteSessions.closeGate = gate.future;

      await tester.tap(find.byKey(const Key('close_remote_session_button')));
      await settleUi(tester);

      // The backend has not answered and the board already lets go.
      expect(inTile(deviceId, find.text('EN ASISTENCIA')), findsNothing);
      expect(
        find.byKey(const ValueKey('board_view_assistance_$deviceId')),
        findsNothing,
      );
      // The request is still ACCEPTED in the last read, but no new start can
      // be pressed while the close is being confirmed.
      final start = find.byKey(
        const ValueKey('board_start_assistance_$requestId'),
      );
      for (final button in tester.widgetList<FilledButton>(start)) {
        expect(button.onPressed, isNull);
      }

      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.completed,
          technician: technicianId,
        ),
      ];
      gate.complete();
      await settleUi(tester);

      expect(remoteSessions.closedIds, [remoteSessionId]);
      expect(inTile(deviceId, find.byType(FilledButton)), findsNothing);
      expect(summaryValue(tester, 'summary_assistance'), '0');
    });

    testWidgets('16. an administrative revocation of the device', (
      tester,
    ) async {
      activeAssistance();
      await pumpConsole(tester);

      // PATCH /devices/:id isActive:false — the backend closes the session
      // (SYSTEM) and the device's sockets.
      devices.devices = [buildDevice(isActive: false, isOnline: false)];
      remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);
      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.completed,
          technician: technicianId,
        ),
      ];
      realtime
        ..emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM')
        ..emitDevicePresenceUpdated(deviceId);
      await settleUi(tester);

      expect(tileOnline(tester, deviceId), isFalse);
      expect(inTile(deviceId, find.byIcon(Icons.block)), findsOneWidget);
      expect(inTile(deviceId, find.text('EN ASISTENCIA')), findsNothing);
      expect(inTile(deviceId, find.byType(FilledButton)), findsNothing);
      expect(summaryValue(tester, 'summary_offline'), '1');
      expect(summaryValue(tester, 'summary_assistance'), '0');
    });

    testWidgets('16. a revoked technician leaves the console cleanly', (
      tester,
    ) async {
      activeAssistance();
      await pumpConsole(tester);
      final cubit = BlocProvider.of<DeviceBoardCubit>(
        tester.element(find.byType(DeviceBoardSection)),
      );

      remoteSessions
        ..closedElsewhere(RemoteSessionEndedBy.system)
        ..currentFailure = const AuthFailure();
      auth.checkStatusError = unauthorized;
      realtime
        ..emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM')
        ..emitServerDisconnected();
      await settleUi(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(DeviceBoardSection), findsNothing);
      expect(cubit.isClosed, isTrue);
      expect(cubit.isListening, isFalse);
      expect(storage.token, isNull);
    });
  });

  group('17-18. duplicates and out of order', () {
    testWidgets('17. a duplicated device or request counts once', (
      tester,
    ) async {
      devices.devices = [buildDevice(), buildDevice()];
      supportRequests.requests = [buildSupportRequest(), buildSupportRequest()];
      await pumpConsole(tester);

      expect(visibleTiles(tester), [deviceId]);
      expect(find.text('1 registrado · 1 conectado'), findsOneWidget);
      expect(summaryValue(tester, 'summary_online'), '1');
      expect(summaryValue(tester, 'summary_pending'), '1');
      expect(find.text('Todos (1)'), findsOneWidget);
    });

    testWidgets('18. an older GET answering last cannot win', (tester) async {
      devices.devices = [buildDevice(isOnline: false)];
      await pumpConsole(tester);

      // A GET leaves while the device is still offline, and stays in flight.
      final gate = Completer<void>();
      devices.loadGate = gate.future;
      realtime.emitDevicePresenceUpdated(deviceId);
      await settleUi(tester);

      // The device connects; its event arrives during that GET.
      devices
        ..devices = [buildDevice(isOnline: true)]
        ..loadGate = null;
      realtime.emitDevicePresenceUpdated(deviceId);
      await settleUi(tester);

      gate.complete();
      await settleUi(tester);

      expect(tileOnline(tester, deviceId), isTrue);
      expect(summaryValue(tester, 'summary_online'), '1');
      expect(devices.loadCount, 3);
    });
  });

  group('19. navigation', () {
    testWidgets('VER ASISTENCIA brings the assistance into view', (
      tester,
    ) async {
      activeAssistance();
      await pumpConsole(tester, size: const Size(1400, 800));
      final scroll = tester
          .widget<SingleChildScrollView>(
            find.byKey(const Key('console_scroll_view')),
          )
          .controller!;

      final view = find.byKey(
        const ValueKey('board_view_assistance_$deviceId'),
      );
      await tester.ensureVisible(view);
      await settleUi(tester);
      expect(scroll.offset, greaterThan(0));

      await tester.tap(view);
      await settleUi(tester);

      // Scrolled back up until the assistance block is fully on screen.
      final assistanceTop = tester
          .getTopLeft(find.byKey(const Key('active_assistance_section')))
          .dy;
      expect(assistanceTop, inInclusiveRange(0, 120));
      expect(scroll.offset, lessThanOrEqualTo(20));
    });

    testWidgets('the summary tiles lead to what they count', (tester) async {
      threeDevices();
      await pumpConsole(tester, size: const Size(900, 700));

      Future<void> tapSummary(String id) async {
        await tester.ensureVisible(find.byKey(Key(id)));
        await settleUi(tester);
        await tester.tap(find.byKey(Key(id)));
        await settleUi(tester);
      }

      await tapSummary('summary_offline');
      expect(filterSelected(tester, 'offline'), isTrue);
      expect(visibleTiles(tester), [deviceB]);
      // The board was brought into view.
      expect(tester.getTopLeft(board()).dy, inInclusiveRange(0, 700));

      await tapSummary('summary_online');
      expect(filterSelected(tester, 'online'), isTrue);

      // Stacked layout: the queue is below the board.
      await tapSummary('summary_pending');
      final top = tester.getTopLeft(find.text('SOLICITUDES DE ASISTENCIA')).dy;
      expect(top, inInclusiveRange(0, 700));

      // No open session: it shows the board, filtered.
      await tapSummary('summary_assistance');
      expect(filterSelected(tester, 'inAssistance'), isTrue);
    });
  });

  group('20. screen sizes', () {
    for (final size in const [
      Size(1920, 1080),
      Size(1280, 800),
      Size(1024, 768),
      Size(760, 900),
      Size(400, 800),
    ]) {
      testWidgets('${size.width.toInt()}x${size.height.toInt()} lays out '
          'without overflow', (tester) async {
        threeDevices();
        devices.devices = [
          ...devices.devices,
          buildDevice(
            id: 'long',
            publicId: '999-999-999',
            name:
                'Tablet con un nombre larguísimo de la línea de envasado '
                'número cuatro, turno noche',
            manufacturer: 'Fabricante Con Nombre Muy Largo',
            model: 'MODELO-EXTRAORDINARIAMENTE-LARGO-0001',
          ),
        ];
        supportRequests.requests = [
          buildSupportRequest(),
          buildSupportRequest(
            id: 'other',
            onDevice: deviceC,
            status: SupportRequestStatus.accepted,
            technician: technicianId,
          ),
        ];
        await pumpConsole(tester, size: size);

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('device_search_field')), findsOneWidget);

        final boardTop = tester.getTopLeft(board()).dy;
        final queueTop = tester
            .getTopLeft(find.text('SOLICITUDES DE ASISTENCIA'))
            .dy;
        if (size.width >= 1280) {
          // Side by side on a desktop.
          expect((boardTop - queueTop).abs(), lessThan(40));
        } else {
          expect(queueTop, greaterThan(boardTop));
        }
      });
    }
  });

  /// WEB Prompt 34: on a narrow row the action shared the free space with a
  /// spacer, so it got half of it and "TOMAR SOLICITUD" broke over several
  /// lines at 420 px (seen in Chrome). The label must stay on one line and
  /// inside the row; the action itself and what it does are unchanged.
  group('P34. narrow row actions stay on one line', () {
    /// What the T10A published in that run: a full diagnostics line under
    /// the action, as on the real row.
    DeviceDiagnostics buildDiagnostics() => DeviceDiagnostics(
      appVersion: '1.4.34',
      appBuildNumber: '434',
      batteryLevel: 100,
      isCharging: true,
      reportedAt: DateTime.now().toUtc().subtract(const Duration(minutes: 2)),
    );

    int lineCount(WidgetTester tester, Finder text) {
      final paragraph = tester.renderObject<RenderParagraph>(text);
      final length = paragraph.text.toPlainText().length;
      return paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: length),
          )
          .map((box) => box.top.round())
          .toSet()
          .length;
    }

    void expectOneLineInsideTile(WidgetTester tester, String label) {
      final text = inTile(deviceId, find.text(label));
      expect(text, findsOneWidget);
      expect(lineCount(tester, text), 1, reason: '$label wrapped');
      final tileRect = tester.getRect(tile(deviceId));
      final textRect = tester.getRect(text);
      expect(textRect.left, greaterThanOrEqualTo(tileRect.left));
      expect(textRect.right, lessThanOrEqualTo(tileRect.right));
    }

    // 400 px is the narrowest width the console is laid out for (group 20).
    for (final width in const [420.0, 400.0, 360.0]) {
      testWidgets('TOMAR SOLICITUD at ${width.toInt()} px', (tester) async {
        devices.devices = [
          buildDevice(
            name: 'Tablet con un nombre largo de la línea de envasado',
            diagnostics: buildDiagnostics(),
          ),
        ];
        supportRequests.requests = [buildSupportRequest()];
        await pumpConsole(tester, size: Size(width, 900));

        expect(tester.takeException(), isNull);
        expectOneLineInsideTile(tester, 'TOMAR SOLICITUD');

        // Still the same assignment, from the same button.
        final assign = find.byKey(
          const ValueKey('board_assign_button_$requestId'),
        );
        await tester.ensureVisible(assign);
        await settleUi(tester);
        await tester.tap(assign);
        await settleUi(tester);
        expect(supportRequests.assignedIds, [requestId]);
      });
    }

    // The test font is wider than the console's: at 420 px it needs a little
    // shrinking here, while in Chrome the label fits at 420 px as it is.
    testWidgets('a compact row with room draws the label at its own size', (
      tester,
    ) async {
      devices.devices = [buildDevice(diagnostics: buildDiagnostics())];
      supportRequests.requests = [buildSupportRequest()];
      await pumpConsole(tester, size: const Size(480, 900));
      expect(
        tester.getSize(tile(deviceId)).width,
        lessThan(DeviceBoardTile.compactBreakpoint),
      );

      final text = inTile(deviceId, find.text('TOMAR SOLICITUD'));
      final paragraph = tester.renderObject<RenderParagraph>(text);
      // Drawn at its own size: no scale between layout and screen.
      expect(tester.getRect(text).width, closeTo(paragraph.size.width, 0.5));
    });

    testWidgets('INICIAR ASISTENCIA at 420 px', (tester) async {
      acceptedByMe();
      await pumpConsole(tester, size: const Size(420, 900));

      expect(tester.takeException(), isNull);
      expectOneLineInsideTile(tester, 'INICIAR ASISTENCIA');
    });

    testWidgets('VER ASISTENCIA at 420 px', (tester) async {
      activeAssistance();
      await pumpConsole(tester, size: const Size(420, 900));

      expect(tester.takeException(), isNull);
      expectOneLineInsideTile(tester, 'VER ASISTENCIA');
    });
  });

  group('21. dispose', () {
    testWidgets('signing out closes the board and its subscriptions', (
      tester,
    ) async {
      threeDevices();
      await pumpConsole(tester);
      final cubit = BlocProvider.of<DeviceBoardCubit>(
        tester.element(find.byType(DeviceBoardSection)),
      );
      expect(cubit.isListening, isTrue);

      await tester.tap(find.byKey(const Key('logout_button')));
      await settleUi(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(cubit.isClosed, isTrue);
      expect(cubit.isListening, isFalse);

      // Late events find nobody listening and break nothing.
      final loadsBefore = devices.loadCount;
      realtime
        ..emitDevicePresenceUpdated(deviceId)
        ..emitSupportRequestQueueUpdated(requestId);
      await settleUi(tester);
      expect(tester.takeException(), isNull);
      expect(devices.loadCount, loadsBefore);
    });
  });

  group('22. paging', () {
    testWidgets('GET /devices is one unpaged list: totals are whole', (
      tester,
    ) async {
      devices.devices = [
        for (var i = 0; i < 75; i++)
          buildDevice(
            id: 'device-$i',
            publicId: '100-000-${i.toString().padLeft(3, '0')}',
            name: 'Tablet $i',
            isOnline: i < 40,
          ),
      ];
      await pumpConsole(tester);

      expect(find.text('75 registrados · 40 conectados'), findsOneWidget);
      expect(summaryValue(tester, 'summary_online'), '40');
      expect(summaryValue(tester, 'summary_offline'), '35');
      expect(find.text('Todos (75)'), findsOneWidget);
      expect(devices.loadCount, 1);

      // The last one is reachable, not cut off by a page.
      await typeSearch(tester, '100-000-074');
      expect(visibleTiles(tester), ['device-74']);
    });
  });
}
