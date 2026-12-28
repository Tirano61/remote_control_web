import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/composition_root.dart';
import 'package:remote_control_web/app/console/dashboard_page.dart';
import 'package:remote_control_web/app/remote_control_app.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/presentation/widgets/presence_indicator.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/signaling/data/technician_signaling_client_impl.dart';
import 'package:remote_control_web/features/support/data/repositories/support_request_repository_impl.dart';
import 'package:remote_control_web/features/support/domain/entities/support_request_status.dart';
import 'package:remote_control_web/features/support/presentation/bloc/support_requests/support_requests_bloc.dart';

import '../../support/auth_test_doubles.dart';
import '../../support/console_test_doubles.dart';
import '../../support/device_administration_test_doubles.dart';
import '../../support/device_applications_test_doubles.dart';
import '../../support/ice_configuration_test_doubles.dart';
import '../../support/realtime_test_doubles.dart';
import '../../support/webrtc_test_doubles.dart';
import '../../support/history_test_doubles.dart';
import '../../support/remote_session_test_doubles.dart';
import '../../support/user_administration_test_doubles.dart';

void main() {
  late FakeAuthRemoteDataSource auth;
  late InMemoryUserTokenStorage storage;
  late FakeDeviceRepository devices;
  late FakeSupportRequestRepository supportRequests;
  late FakeRemoteSessionRepository remoteSessions;
  late FakeTechnicianRealtimeClient realtime;

  setUp(() {
    auth = FakeAuthRemoteDataSource();
    storage = InMemoryUserTokenStorage()..token = 'stored-user-jwt';
    auth.checkStatusResponse = technicianSession;
    devices = FakeDeviceRepository();
    supportRequests = FakeSupportRequestRepository();
    remoteSessions = FakeRemoteSessionRepository();
    realtime = FakeTechnicianRealtimeClient();
  });

  /// Opens the console with a restored `tecnico` session.
  Future<void> pumpConsole(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1200);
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
    await tester.pumpAndSettle();
  }

  Future<void> tapAssign(WidgetTester tester, String id) async {
    await tester.tap(find.byKey(ValueKey('assign_button_$id')));
    await tester.pumpAndSettle();
  }

  group('initial load', () {
    testWidgets('both sections are loaded independently', (tester) async {
      devices.devices = [buildDevice()];
      supportRequests.requests = [buildSupportRequest()];

      await pumpConsole(tester);

      expect(find.byType(DashboardPage), findsOneWidget);
      expect(find.text('SOLICITUDES DE ASISTENCIA'), findsOneWidget);
      expect(find.text('DISPOSITIVOS'), findsOneWidget);
      expect(devices.loadCount, 1);
      expect(supportRequests.loadCount, 1);
    });

    testWidgets('a devices failure does not hide the support requests', (
      tester,
    ) async {
      devices.failure = const NetworkFailure();
      supportRequests.requests = [buildSupportRequest()];

      await pumpConsole(tester);

      expect(
        find.textContaining('No se pudieron cargar los dispositivos'),
        findsOneWidget,
      );
      expect(find.text('TOMAR SOLICITUD'), findsOneWidget);
      // A failed load never ends the session.
      expect(storage.token, 'tecnico-jwt');
    });

    testWidgets('a support failure does not hide the devices', (tester) async {
      devices.devices = [buildDevice()];
      supportRequests.loadFailure = const NetworkFailure();

      await pumpConsole(tester);

      expect(
        find.textContaining('No se pudieron cargar las solicitudes'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('device_board_tile_$deviceId')),
        findsOneWidget,
      );
      expect(find.text('Tablet Prueba'), findsWidgets);
    });

    testWidgets('a failed section offers a retry that reloads it', (
      tester,
    ) async {
      devices.failure = const NetworkFailure();
      await pumpConsole(tester);
      expect(devices.loadCount, 1);

      devices
        ..failure = null
        ..devices = [buildDevice()];
      await tester.tap(find.widgetWithText(FilledButton, 'REINTENTAR'));
      await tester.pumpAndSettle();

      expect(devices.loadCount, 2);
      expect(
        find.byKey(const ValueKey('device_board_tile_$deviceId')),
        findsOneWidget,
      );
    });
  });

  group('devices', () {
    testWidgets('renders the documented fields and the readable id', (
      tester,
    ) async {
      devices.devices = [buildDevice()];

      await pumpConsole(tester);

      final tile = find.byKey(const ValueKey('device_board_tile_$deviceId'));
      Finder inTile(Finder finder) =>
          find.descendant(of: tile, matching: finder);
      expect(inTile(find.text('Tablet Prueba')), findsOneWidget);
      expect(
        inTile(find.byKey(const ValueKey('device_public_id_$deviceId'))),
        findsOneWidget,
      );
      expect(inTile(find.text('132-491-092')), findsOneWidget);
      expect(
        inTile(find.text('SKY SKY_PAD10MAX · Android 14')),
        findsOneWidget,
      );
    });

    testWidgets('online and offline are shown as sent by the backend', (
      tester,
    ) async {
      devices.devices = [
        buildDevice(id: 'on', publicId: '111-111-111', isOnline: true),
        buildDevice(id: 'off', publicId: '222-222-222', isOnline: false),
      ];

      await pumpConsole(tester);

      expect(find.text('Online'), findsWidgets);
      expect(find.text('Offline'), findsWidgets);
      expect(find.text('2 registrados · 1 conectado'), findsOneWidget);
    });
  });

  group('WAITING', () {
    testWidgets('shows the device, the state and the action', (tester) async {
      supportRequests.requests = [buildSupportRequest()];

      await pumpConsole(tester);

      expect(find.text('Tablet Prueba'), findsWidgets);
      expect(find.text('132-491-092'), findsWidgets);
      expect(find.text('SKY_PAD10MAX'), findsWidgets);
      expect(find.text('Estado: Esperando técnico'), findsOneWidget);
      expect(find.text('TOMAR SOLICITUD'), findsOneWidget);
      expect(find.textContaining('Solicitada hace'), findsOneWidget);
    });

    testWidgets('an empty queue says so', (tester) async {
      await pumpConsole(tester);

      expect(
        find.text('No hay solicitudes esperando un técnico.'),
        findsOneWidget,
      );
      expect(find.text('TOMAR SOLICITUD'), findsNothing);
    });

    testWidgets('the action is disabled while the device is offline', (
      tester,
    ) async {
      supportRequests.requests = [buildSupportRequest(isDeviceOnline: false)];

      await pumpConsole(tester);

      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'TOMAR SOLICITUD'),
      );
      expect(button.onPressed, isNull);
      expect(
        find.textContaining('El dispositivo está desconectado'),
        findsOneWidget,
      );
    });
  });

  group('TOMAR SOLICITUD', () {
    testWidgets('assigns the request and waits for the tablet', (tester) async {
      supportRequests.requests = [buildSupportRequest()];
      await pumpConsole(tester);

      await tapAssign(tester, requestId);

      expect(supportRequests.assignedIds, [requestId]);
      expect(find.text(kAssignSucceededNotice), findsOneWidget);
      expect(find.text('TOMAR SOLICITUD'), findsNothing);
      expect(
        find.text('Estado: Esperando autorización del usuario'),
        findsOneWidget,
      );
      expect(find.text('ASIGNADAS A TI (1)'), findsOneWidget);
    });

    testWidgets('a double click only sends one request', (tester) async {
      supportRequests.requests = [buildSupportRequest()];
      final gate = Completer<void>();
      supportRequests.assignGate = gate.future;
      await pumpConsole(tester);

      final button = find.byKey(ValueKey('assign_button_$requestId'));
      await tester.tap(button);
      await tester.pump();
      // Second click while the first call is still in flight.
      await tester.tap(button);
      await tester.pump();

      expect(supportRequests.assignedIds, [requestId]);
      expect(
        tester.widget<FilledButton>(button).onPressed,
        isNull,
        reason: 'the button must be disabled while the call is in flight',
      );

      gate.complete();
      await tester.pumpAndSettle();
      expect(supportRequests.assignedIds, [requestId]);
    });

    testWidgets('a 409 shows a short message and refreshes both lists', (
      tester,
    ) async {
      devices.devices = [buildDevice()];
      supportRequests
        ..requests = [buildSupportRequest()]
        ..assignFailure = const ConflictFailure(kAssignConflictMessage)
        ..requestsAfterFirstLoad = [
          buildSupportRequest(
            status: SupportRequestStatus.assigned,
            technician: 'another-technician',
          ),
        ];
      await pumpConsole(tester);
      expect(devices.loadCount, 1);

      await tapAssign(tester, requestId);

      expect(find.text(kAssignConflictMessage), findsOneWidget);
      // No technical exception reaches the user.
      expect(find.textContaining('Exception'), findsNothing);
      expect(find.textContaining('409'), findsNothing);
      // The queue was re-read, and so was the device list.
      expect(supportRequests.loadCount, 2);
      expect(devices.loadCount, 2);
      expect(find.text('TOMAR SOLICITUD'), findsNothing);
      expect(find.text('EN CURSO CON OTROS TÉCNICOS (1)'), findsOneWidget);
    });

    testWidgets('a 403 reports a permissions error and keeps the session', (
      tester,
    ) async {
      supportRequests
        ..requests = [buildSupportRequest()]
        ..assignFailure = const ForbiddenFailure(
          'No tienes permisos para tomar solicitudes de asistencia.',
        );
      await pumpConsole(tester);

      await tapAssign(tester, requestId);

      expect(
        find.text('No tienes permisos para tomar solicitudes de asistencia.'),
        findsOneWidget,
      );
      // The session survives: 403 is authorisation, not authentication.
      expect(find.byType(DashboardPage), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(storage.token, 'tecnico-jwt');
      // The request stays takeable: only this user may not take it.
      expect(find.text('TOMAR SOLICITUD'), findsOneWidget);
    });

    testWidgets('a 401 drops the session and returns to the login page', (
      tester,
    ) async {
      supportRequests
        ..requests = [buildSupportRequest()]
        ..assignFailure = const AuthFailure();
      await pumpConsole(tester);
      expect(storage.token, 'tecnico-jwt');

      await tapAssign(tester, requestId);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(DashboardPage), findsNothing);
      expect(storage.token, isNull);
    });

    testWidgets('a 401 while loading devices also ends the session', (
      tester,
    ) async {
      devices.failure = const AuthFailure();

      await pumpConsole(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(storage.token, isNull);
    });
  });

  group('refresh', () {
    testWidgets('ACTUALIZAR reloads devices and support requests', (
      tester,
    ) async {
      devices.devices = [buildDevice()];
      supportRequests.requests = [buildSupportRequest()];
      await pumpConsole(tester);

      await tester.tap(find.byKey(const Key('console_refresh_button')));
      await tester.pumpAndSettle();

      expect(devices.loadCount, 2);
      expect(supportRequests.loadCount, 2);
      // Refreshing must not re-validate the session.
      expect(auth.checkStatusTokens, hasLength(1));
    });

    testWidgets('an ASSIGNED request becomes ACCEPTED after refreshing', (
      tester,
    ) async {
      supportRequests
        ..requests = [
          buildSupportRequest(
            status: SupportRequestStatus.assigned,
            technician: technicianId,
          ),
        ]
        ..requestsAfterFirstLoad = [
          buildSupportRequest(
            status: SupportRequestStatus.accepted,
            technician: technicianId,
          ),
        ];
      await pumpConsole(tester);
      expect(
        find.text('Estado: Esperando autorización del usuario'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('support_refresh_button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Estado: Usuario autorizó la asistencia'),
        findsOneWidget,
      );
      // An accepted request is what authorises starting an assistance.
      expect(find.text('INICIAR ASISTENCIA'), findsOneWidget);
    });

    testWidgets('a REJECTED request moves to the history', (tester) async {
      supportRequests
        ..requests = [
          buildSupportRequest(
            status: SupportRequestStatus.assigned,
            technician: technicianId,
          ),
        ]
        ..requestsAfterFirstLoad = [
          buildSupportRequest(
            status: SupportRequestStatus.rejected,
            technician: technicianId,
            closedAt: DateTime.utc(2026, 3, 11, 9, 32),
          ),
        ];
      await pumpConsole(tester);

      await tester.tap(find.byKey(const Key('support_refresh_button')));
      await tester.pumpAndSettle();

      expect(find.text('ASIGNADAS A TI (1)'), findsNothing);
      expect(find.text('HISTORIAL (1)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('support_history_tile')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Usuario rechazó la asistencia'),
        findsOneWidget,
      );
    });

    testWidgets('CANCELLED and COMPLETED are history too', (tester) async {
      supportRequests.requests = [
        buildSupportRequest(id: 'c', status: SupportRequestStatus.cancelled),
        buildSupportRequest(id: 'd', status: SupportRequestStatus.completed),
      ];

      await pumpConsole(tester);

      expect(find.text('HISTORIAL (2)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('support_history_tile')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Solicitud cancelada'), findsOneWidget);
      expect(find.textContaining('Asistencia finalizada'), findsOneWidget);
    });
  });

  group('support-request:updated', () {
    final assigned = buildSupportRequest(
      status: SupportRequestStatus.assigned,
      technician: technicianId,
    );

    testWidgets(
      'the tablet accepts and INICIAR ASISTENCIA appears without F5',
      (tester) async {
        supportRequests
          ..requests = [assigned]
          ..requestsAfterFirstLoad = [
            buildSupportRequest(
              status: SupportRequestStatus.accepted,
              technician: technicianId,
            ),
          ];
        await pumpConsole(tester);
        expect(
          find.text('Estado: Esperando autorización del usuario'),
          findsOneWidget,
        );
        expect(find.text('INICIAR ASISTENCIA'), findsNothing);

        // The backend committed ACCEPTED and told the assigned technician.
        realtime.emitSupportRequestUpdated(requestId);
        await tester.pumpAndSettle();

        expect(supportRequests.loadCount, 2);
        expect(
          find.text('Estado: Usuario autorizó la asistencia'),
          findsOneWidget,
        );
        expect(find.text('INICIAR ASISTENCIA'), findsOneWidget);
        // Nothing was started on the technician's behalf.
        expect(remoteSessions.createdSupportRequestIds, isEmpty);
      },
    );

    testWidgets('the tablet rejects and the request moves to the history', (
      tester,
    ) async {
      supportRequests
        ..requests = [assigned]
        ..requestsAfterFirstLoad = [
          buildSupportRequest(
            status: SupportRequestStatus.rejected,
            technician: technicianId,
            closedAt: DateTime.utc(2026, 3, 11, 9, 32),
          ),
        ];
      await pumpConsole(tester);

      realtime.emitSupportRequestUpdated(requestId);
      await tester.pumpAndSettle();

      // Exactly what ACTUALIZAR or an F5 would show.
      expect(find.text('ASIGNADAS A TI (1)'), findsNothing);
      expect(find.text('HISTORIAL (1)'), findsOneWidget);
      expect(find.text('INICIAR ASISTENCIA'), findsNothing);
    });

    testWidgets('the tablet cancels and the request moves to the history', (
      tester,
    ) async {
      supportRequests
        ..requests = [assigned]
        ..requestsAfterFirstLoad = [
          buildSupportRequest(
            status: SupportRequestStatus.cancelled,
            technician: technicianId,
            closedAt: DateTime.utc(2026, 3, 11, 9, 32),
          ),
        ];
      await pumpConsole(tester);

      realtime.emitSupportRequestUpdated(requestId);
      await tester.pumpAndSettle();

      expect(find.text('HISTORIAL (1)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('support_history_tile')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Solicitud cancelada'), findsOneWidget);
    });

    testWidgets('an acceptance during a GET in flight still shows up', (
      tester,
    ) async {
      supportRequests.requests = [assigned];
      await pumpConsole(tester);
      final gate = Completer<void>();
      supportRequests.loadGate = gate.future;

      // GET #1 is out and reads ASSIGNED.
      await tester.tap(find.byKey(const Key('support_refresh_button')));
      await tester.pump();

      // The tablet accepts: commit, then the event, while GET #1 travels.
      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.accepted,
          technician: technicianId,
        ),
      ];
      realtime.emitSupportRequestUpdated(requestId);
      await tester.pump();
      expect(supportRequests.loadCount, 2);

      gate.complete();
      await tester.pumpAndSettle();

      // GET #1 answered ASSIGNED, GET #2 ACCEPTED — without F5.
      expect(supportRequests.loadCount, 3);
      expect(
        find.text('Estado: Usuario autorizó la asistencia'),
        findsOneWidget,
      );
      expect(find.text('INICIAR ASISTENCIA'), findsOneWidget);
    });

    testWidgets('a 401 with a refresh pending signs out without another GET', (
      tester,
    ) async {
      supportRequests.requests = [assigned];
      await pumpConsole(tester);
      final gate = Completer<void>();
      supportRequests.loadGate = gate.future;
      await tester.tap(find.byKey(const Key('support_refresh_button')));
      await tester.pump();
      realtime.emitSupportRequestUpdated(requestId);
      await tester.pump();

      supportRequests.loadFailure = const AuthFailure();
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(storage.token, isNull);
      expect(supportRequests.loadCount, 2);
    });

    testWidgets('a 401 on the refresh ends the session as usual', (
      tester,
    ) async {
      supportRequests.requests = [assigned];
      await pumpConsole(tester);

      supportRequests.loadFailure = const AuthFailure();
      realtime.emitSupportRequestUpdated(requestId);
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(DashboardPage), findsNothing);
      expect(storage.token, isNull);
      expect(realtime.disconnectCount, greaterThanOrEqualTo(1));
    });
  });

  group('support-request:queue-updated', () {
    const otherTechnicianId = '99999999-8888-7777-6666-555555555555';

    testWidgets('a new WAITING request appears without ACTUALIZAR or F5', (
      tester,
    ) async {
      supportRequests
        ..requests = []
        ..requestsAfterFirstLoad = [buildSupportRequest()];
      await pumpConsole(tester);
      expect(
        find.text('No hay solicitudes esperando un técnico.'),
        findsOneWidget,
      );
      expect(find.text('TOMAR SOLICITUD'), findsNothing);

      // The tablet asked for help; every console is told the queue changed.
      realtime.emitSupportRequestQueueUpdated(requestId);
      await tester.pumpAndSettle();

      expect(supportRequests.loadCount, 2);
      expect(
        find.byKey(const ValueKey('assign_button_$requestId')),
        findsOneWidget,
      );
      expect(
        find.text('No hay solicitudes esperando un técnico.'),
        findsNothing,
      );
    });

    testWidgets('a request taken by another technician stops being available', (
      tester,
    ) async {
      supportRequests
        ..requests = [buildSupportRequest()]
        ..requestsAfterFirstLoad = [
          buildSupportRequest(
            status: SupportRequestStatus.assigned,
            technician: otherTechnicianId,
            assignedAt: DateTime.utc(2026, 3, 11, 9, 31),
          ),
        ];
      await pumpConsole(tester);
      expect(
        find.byKey(const ValueKey('assign_button_$requestId')),
        findsOneWidget,
      );

      realtime.emitSupportRequestQueueUpdated(requestId);
      await tester.pumpAndSettle();

      // Exactly what ACTUALIZAR shows for somebody else's request.
      expect(
        find.byKey(const ValueKey('assign_button_$requestId')),
        findsNothing,
      );
      expect(find.text('TOMAR SOLICITUD'), findsNothing);
      expect(find.text('EN CURSO CON OTROS TÉCNICOS (1)'), findsOneWidget);
      expect(find.text('ASIGNADAS A TI (1)'), findsNothing);
      expect(supportRequests.assignedIds, isEmpty);
    });

    testWidgets('a WAITING request cancelled by the tablet leaves the queue', (
      tester,
    ) async {
      supportRequests
        ..requests = [buildSupportRequest()]
        ..requestsAfterFirstLoad = [
          buildSupportRequest(
            status: SupportRequestStatus.cancelled,
            closedAt: DateTime.utc(2026, 3, 11, 9, 31),
          ),
        ];
      await pumpConsole(tester);

      realtime.emitSupportRequestQueueUpdated(requestId);
      await tester.pumpAndSettle();

      expect(find.text('TOMAR SOLICITUD'), findsNothing);
      expect(find.text('HISTORIAL (1)'), findsOneWidget);
      await tester.tap(find.byKey(const Key('support_history_tile')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Solicitud cancelada'), findsOneWidget);
    });

    testWidgets('a 401 on the refresh ends the session as usual', (
      tester,
    ) async {
      supportRequests.requests = [buildSupportRequest()];
      await pumpConsole(tester);

      supportRequests.loadFailure = const AuthFailure();
      realtime.emitSupportRequestQueueUpdated(requestId);
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(storage.token, isNull);
      expect(realtime.disconnectCount, greaterThanOrEqualTo(1));
    });
  });

  group('device:presence-updated', () {
    /// Presence as each section renders it: the device table uses the full
    /// indicator, a support request card the compact one.
    List<bool> tablePresence(WidgetTester tester) => tester
        .widgetList<PresenceIndicator>(find.byType(PresenceIndicator))
        .where((indicator) => !indicator.compact)
        .map((indicator) => indicator.isOnline)
        .toList();
    List<bool> cardPresence(WidgetTester tester) => tester
        .widgetList<PresenceIndicator>(find.byType(PresenceIndicator))
        .where((indicator) => indicator.compact)
        .map((indicator) => indicator.isOnline)
        .toList();

    bool assignEnabled(WidgetTester tester, String key) =>
        tester.widget<FilledButton>(find.byKey(ValueKey(key))).onPressed !=
        null;

    void backendPresence({required bool isOnline}) {
      devices.devices = [buildDevice(isOnline: isOnline)];
      supportRequests.requests = [
        buildSupportRequest(isDeviceOnline: isOnline),
      ];
    }

    Future<void> connect(WidgetTester tester) async {
      realtime.emitConnected();
      await tester.pumpAndSettle();
    }

    testWidgets('OFFLINE -> ONLINE updates both sections without ACTUALIZAR', (
      tester,
    ) async {
      backendPresence(isOnline: false);
      await pumpConsole(tester);
      await connect(tester);
      expect(tablePresence(tester), [false]);
      expect(cardPresence(tester), [false]);
      expect(find.text('1 registrado · 0 conectados'), findsOneWidget);
      expect(
        find.textContaining('El dispositivo está desconectado'),
        findsOneWidget,
      );

      backendPresence(isOnline: true);
      realtime.emitDevicePresenceUpdated(deviceId);
      await tester.pumpAndSettle();

      expect(tablePresence(tester), [true]);
      expect(cardPresence(tester), [true]);
      expect(find.text('1 registrado · 1 conectado'), findsOneWidget);
      // The card and the board follow: the request can be taken now.
      expect(assignEnabled(tester, 'assign_button_$requestId'), isTrue);
      expect(assignEnabled(tester, 'board_assign_button_$requestId'), isTrue);
      expect(
        find.textContaining('El dispositivo está desconectado'),
        findsNothing,
      );
    });

    testWidgets('ONLINE -> OFFLINE updates both sections as well', (
      tester,
    ) async {
      backendPresence(isOnline: true);
      await pumpConsole(tester);
      await connect(tester);
      expect(tablePresence(tester), [true]);
      expect(cardPresence(tester), [true]);

      backendPresence(isOnline: false);
      realtime.emitDevicePresenceUpdated(deviceId);
      await tester.pumpAndSettle();

      expect(tablePresence(tester), [false]);
      expect(cardPresence(tester), [false]);
      expect(assignEnabled(tester, 'assign_button_$requestId'), isFalse);
      expect(assignEnabled(tester, 'board_assign_button_$requestId'), isFalse);
    });

    testWidgets('a reconnection reconciles what was missed meanwhile', (
      tester,
    ) async {
      backendPresence(isOnline: false);
      await pumpConsole(tester);
      await connect(tester);

      realtime.emitReconnecting();
      await tester.pumpAndSettle();
      backendPresence(isOnline: true);
      await connect(tester);

      expect(tablePresence(tester), [true]);
      expect(cardPresence(tester), [true]);
    });

    testWidgets('a 401 on the presence refresh ends the session as usual', (
      tester,
    ) async {
      backendPresence(isOnline: false);
      await pumpConsole(tester);
      await connect(tester);

      devices.failure = const AuthFailure();
      realtime.emitDevicePresenceUpdated(deviceId);
      await tester.pumpAndSettle();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(storage.token, isNull);
    });
  });

  group('security', () {
    testWidgets('the User JWT is never rendered', (tester) async {
      devices.devices = [buildDevice()];
      supportRequests.requests = [buildSupportRequest()];

      await pumpConsole(tester);

      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map(
            (widget) =>
                '${widget.data ?? ''}${widget.textSpan?.toPlainText() ?? ''}',
          )
          .join('\n');
      expect(texts, isNot(contains('tecnico-jwt')));
      expect(texts, isNot(contains('Bearer')));
      expect(texts, isNot(contains('Authorization')));
    });
  });
}
