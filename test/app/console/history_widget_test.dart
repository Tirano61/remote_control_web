import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/composition_root.dart';
import 'package:remote_control_web/app/remote_control_app.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_ended_by.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_page.dart';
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

/// WEB Prompt 30: the history of assistances inside the console.
void main() {
  late FakeAuthRemoteDataSource auth;
  late InMemoryUserTokenStorage storage;
  late FakeDeviceRepository devices;
  late FakeSupportRequestRepository supportRequests;
  late FakeRemoteSessionRepository remoteSessions;
  late FakeRemoteSessionHistoryRepository history;
  late FakeTechnicianRealtimeClient realtime;
  late FakeWebRtcPeerClient peers;
  late FakeRemoteVideoRendererFactory renderers;

  setUp(() {
    auth = FakeAuthRemoteDataSource()..checkStatusResponse = technicianSession;
    storage = InMemoryUserTokenStorage()..token = 'stored-user-jwt';
    devices = FakeDeviceRepository();
    supportRequests = FakeSupportRequestRepository();
    remoteSessions = FakeRemoteSessionRepository();
    history = FakeRemoteSessionHistoryRepository();
    realtime = FakeTechnicianRealtimeClient();
    peers = FakeWebRtcPeerClient();
    renderers = FakeRemoteVideoRendererFactory();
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
          remoteSessionRepository: remoteSessions,
          remoteSessionHistoryRepository: history,
          pendingRemoteSessionCloseStore:
              InMemoryPendingRemoteSessionCloseStore(),
          technicianRealtimeClient: realtime,
          technicianSignalingClient: TechnicianSignalingClientImpl(
            transport: realtime,
          ),
          webRtcPeerClient: peers,
          iceConfigurationRepository: FakeIceConfigurationRepository(),
          remoteVideoRendererFactory: renderers.create,
          localCalendar: const FixedOffsetLocalCalendar(Duration(hours: -3)),
        ),
      ),
    );
    await settleUi(tester);
    realtime.emitConnected();
    await settleUi(tester);
  }

  Future<void> openHistory(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('console_nav_history')));
    await settleUi(tester);
  }

  Future<void> openPanel(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('console_nav_panel')));
    await settleUi(tester);
  }

  Finder historySection() => find.byKey(const Key('history_section'));

  void answerWith(List<int> sizes, {int total = 45}) {
    history.responder = (request) {
      final count = request.page <= sizes.length ? sizes[request.page - 1] : 0;
      return Success(
        RemoteSessionHistoryPage(
          items: buildHistoryEntries(
            count,
            offset: (request.page - 1) * request.limit,
          ),
          page: request.page,
          limit: request.limit,
          total: total,
          totalPages: (total / request.limit).ceil(),
        ),
      );
    };
  }

  group('navigation', () {
    testWidgets('the console opens on the panel and reads no history', (
      tester,
    ) async {
      await pumpConsole(tester);

      expect(find.byKey(const Key('console_scroll_view')), findsOneWidget);
      expect(historySection(), findsNothing);
      expect(history.requests, isEmpty);
    });

    testWidgets('Historial shows the history, Panel brings the panel back', (
      tester,
    ) async {
      history.responder = (_) =>
          Success(buildHistoryPage(buildHistoryEntries(2)));
      await pumpConsole(tester);

      await openHistory(tester);
      expect(historySection(), findsOneWidget);
      expect(find.text('Historial de asistencias'), findsOneWidget);
      expect(find.byKey(const Key('console_scroll_view')), findsNothing);
      expect(history.requests, hasLength(1));

      await openPanel(tester);
      expect(find.byKey(const Key('console_scroll_view')), findsOneWidget);
      expect(historySection(), findsNothing);

      // Back again: same rows, no new read.
      await openHistory(tester);
      expect(
        find.byKey(
          const ValueKey('history_row_00000000-0000-4000-8000-000000000001'),
        ),
        findsOneWidget,
      );
      expect(history.requests, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('ACTUALIZAR in the header re-reads the history only', (
      tester,
    ) async {
      await pumpConsole(tester);
      await openHistory(tester);
      final devicesBefore = devices.loadCount;

      await tester.tap(find.byKey(const Key('console_refresh_button')));
      await settleUi(tester);

      expect(history.requests, hasLength(2));
      expect(devices.loadCount, devicesBefore);
    });
  });

  group('roles', () {
    testWidgets('a technician sees their rows without a technician column', (
      tester,
    ) async {
      history.responder = (_) =>
          Success(buildHistoryPage(buildHistoryEntries(3)));
      await pumpConsole(tester);
      await openHistory(tester);

      expect(find.text('Tus asistencias · horas en UTC−03:00'), findsOneWidget);
      expect(find.text('FECHA Y HORA'), findsOneWidget);
      expect(find.text('TÉCNICO'), findsNothing);
      expect(find.byKey(const Key('history_technician_filter')), findsNothing);
      expect(history.requests.single.technicianId, isNull);
    });

    testWidgets('an admin sees every technician and can filter by one', (
      tester,
    ) async {
      auth.checkStatusResponse = adminSession;
      history.responder = (request) => Success(
        buildHistoryPage([
          ...buildHistoryEntries(1),
          ...buildHistoryEntries(
            1,
            offset: 1,
            technicianId: otherHistoryTechnicianId,
            technicianName: 'Bruno Díaz',
          ),
        ]),
      );
      await pumpConsole(tester);
      await openHistory(tester);

      expect(
        find.text('Asistencias de todos los técnicos · horas en UTC−03:00'),
        findsOneWidget,
      );
      expect(find.text('TÉCNICO'), findsOneWidget);
      expect(find.text('Ana Torres'), findsOneWidget);
      expect(find.text('Bruno Díaz'), findsOneWidget);

      await tester.tap(find.byKey(const Key('history_technician_filter')));
      await settleUi(tester);
      await tester.tap(find.text('Bruno Díaz').last);
      await settleUi(tester);

      expect(history.requests.last.technicianId, otherHistoryTechnicianId);
      expect(history.requests.last.page, 1);
    });

    testWidgets('an account without a technician role never reaches it', (
      tester,
    ) async {
      auth.checkStatusResponse = plainUserSession;
      await pumpConsole(tester);

      expect(find.byKey(const Key('console_nav_history')), findsNothing);
      expect(history.requests, isEmpty);
    });

    testWidgets('403: access denied inside the history, still signed in', (
      tester,
    ) async {
      history.responder = (_) => const Failed(
        ForbiddenFailure('No tienes permisos para consultar este historial.'),
      );
      await pumpConsole(tester);
      await openHistory(tester);

      expect(find.textContaining('Acceso denegado'), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(storage.token, isNotNull);
    });
  });

  group('table', () {
    testWidgets('a row shows date, device, id, duration, status and closer', (
      tester,
    ) async {
      history.responder = (_) => Success(
        buildHistoryPage([
          buildHistoryEntry(
            createdAt: DateTime.utc(2026, 12, 9, 2, 30),
            activeDurationSeconds: 4320,
            endedBy: RemoteSessionEndedBy.system,
          ),
        ]),
      );
      await pumpConsole(tester);
      await openHistory(tester);

      // 02:30 UTC is 23:30 of the day before at UTC−03:00.
      expect(find.text('08/12/2026 23:30'), findsOneWidget);
      expect(find.text('Tablet Tolva 01'), findsOneWidget);
      expect(find.text('384-729-142'), findsOneWidget);
      expect(find.text('1 h 12 min'), findsOneWidget);
      expect(find.text('FINALIZADA'), findsOneWidget);
      expect(find.text('Sistema'), findsOneWidget);
      expect(find.text('VER DETALLE'), findsOneWidget);
    });

    testWidgets('a session that never connected says so, never 0 min', (
      tester,
    ) async {
      history.responder = (_) => Success(
        buildHistoryPage([
          buildHistoryEntry(
            connected: false,
            activeDurationSeconds: null,
            endedBy: RemoteSessionEndedBy.device,
          ),
        ]),
      );
      await pumpConsole(tester);
      await openHistory(tester);

      expect(find.text(kNeverConnectedLabel), findsOneWidget);
      final row = find.byKey(
        const ValueKey('history_row_3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10'),
      );
      expect(
        find.descendant(of: row, matching: find.text('Dispositivo')),
        findsOneWidget,
      );
      expect(find.textContaining('0 min'), findsNothing);
    });

    testWidgets('empty history', (tester) async {
      await pumpConsole(tester);
      await openHistory(tester);

      expect(find.byKey(const Key('history_empty')), findsOneWidget);
      expect(
        find.text('Todavía no hay asistencias registradas.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('history_pagination')), findsNothing);
    });

    testWidgets('no match for the filters offers to clear them', (
      tester,
    ) async {
      await pumpConsole(tester);
      await openHistory(tester);
      await tester.tap(find.byKey(const Key('history_status_filter')));
      await settleUi(tester);
      await tester.tap(find.text('Activas (ACTIVE)').last);
      await settleUi(tester);

      expect(history.requests.last.status, RemoteSessionStatus.active);
      expect(find.byKey(const Key('history_no_matches')), findsOneWidget);

      await tester.tap(find.text('LIMPIAR FILTROS').last);
      await settleUi(tester);
      expect(history.requests.last.status, RemoteSessionStatus.closed);
      expect(find.byKey(const Key('history_empty')), findsOneWidget);
    });
  });

  group('pagination', () {
    testWidgets('first, next, last and previous page come from the backend', (
      tester,
    ) async {
      answerWith([20, 20, 5]);
      await pumpConsole(tester);
      await openHistory(tester);

      expect(
        find.text('1–20 de 45 asistencias · Página 1 de 3'),
        findsOneWidget,
      );
      final previous = find.byKey(const Key('history_previous_page'));
      final next = find.byKey(const Key('history_next_page'));
      expect(tester.widget<ButtonStyleButton>(previous).onPressed, isNull);

      await tester.ensureVisible(next);
      await tester.tap(next);
      await settleUi(tester);
      expect(history.requests.last.page, 2);
      expect(
        find.text('21–40 de 45 asistencias · Página 2 de 3'),
        findsOneWidget,
      );

      await tester.ensureVisible(next);
      await tester.tap(next);
      await settleUi(tester);
      expect(
        find.text('41–45 de 45 asistencias · Página 3 de 3'),
        findsOneWidget,
      );
      expect(tester.widget<ButtonStyleButton>(next).onPressed, isNull);

      await tester.ensureVisible(previous);
      await tester.tap(previous);
      await settleUi(tester);
      expect(history.requests.last.page, 2);
    });

    testWidgets('changing the page size goes back to page 1', (tester) async {
      answerWith([20, 20, 5]);
      await pumpConsole(tester);
      await openHistory(tester);
      final next = find.byKey(const Key('history_next_page'));
      await tester.ensureVisible(next);
      await tester.tap(next);
      await settleUi(tester);

      final size = find.byKey(const Key('history_page_size'));
      await tester.ensureVisible(size);
      await tester.tap(size);
      await settleUi(tester);
      await tester.tap(find.text('50').last);
      await settleUi(tester);

      expect(history.requests.last.limit, 50);
      expect(history.requests.last.page, 1);
    });

    testWidgets('a page that no longer exists offers the last one', (
      tester,
    ) async {
      history.responder = (request) => Success(
        RemoteSessionHistoryPage(
          items: request.page == 1 ? buildHistoryEntries(20) : const [],
          page: request.page,
          limit: 20,
          total: request.page == 1 ? 45 : 18,
          totalPages: request.page == 1 ? 3 : 1,
        ),
      );
      await pumpConsole(tester);
      await openHistory(tester);
      final next = find.byKey(const Key('history_next_page'));
      await tester.ensureVisible(next);
      await tester.tap(next);
      await settleUi(tester);

      expect(
        find.byKey(const Key('history_page_out_of_range')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('history_go_to_valid_page')));
      await settleUi(tester);
      expect(history.requests.last.page, 1);
    });
  });

  group('filters', () {
    testWidgets('a device typed by public id is resolved to its UUID', (
      tester,
    ) async {
      devices.devices = [
        buildDevice(),
        buildDevice(
          id: '660e8400-e29b-41d4-a716-446655440001',
          publicId: '384-729-142',
          name: 'Tablet Tolva 01',
        ),
      ];
      await pumpConsole(tester);
      await openHistory(tester);

      await tester.enterText(
        find.byKey(const Key('history_device_filter')),
        '384729',
      );
      await settleUi(tester);
      // Typing alone sends nothing.
      expect(history.requests, hasLength(1));

      await tester.tap(find.text('Tablet Tolva 01 · 384-729-142'));
      await settleUi(tester);

      expect(
        history.requests.last.deviceId,
        '660e8400-e29b-41d4-a716-446655440001',
      );
      expect(
        find.byKey(const Key('history_device_filter_chip')),
        findsOneWidget,
      );
    });

    testWidgets('a picked day is sent as the local midnight', (tester) async {
      await pumpConsole(tester);
      await openHistory(tester);
      final today = DateTime.now().toUtc().add(const Duration(hours: -3));

      await tester.tap(find.byKey(const Key('history_date_from')));
      await settleUi(tester);
      await tester.tap(find.text('1').last);
      await tester.tap(find.text('ACEPTAR'));
      await settleUi(tester);

      final dateFrom = history.requests.last.dateFrom!;
      expect(dateFrom.instant, DateTime.utc(today.year, today.month, 1, 3));
      expect(dateFrom.offset, const Duration(hours: -3));
      expect(history.requests.last.dateTo, isNull);
    });
  });

  group('detail', () {
    testWidgets('built from the row, without GET /remote-sessions/:id', (
      tester,
    ) async {
      history.responder = (_) => Success(
        buildHistoryPage([
          buildHistoryEntry(
            createdAt: DateTime.utc(2026, 12, 9, 10),
            connectedAt: DateTime.utc(2026, 12, 9, 10, 1),
            endedAt: DateTime.utc(2026, 12, 9, 10, 16),
            activeDurationSeconds: 900,
            endedBy: RemoteSessionEndedBy.system,
          ),
        ]),
      );
      await pumpConsole(tester);
      await openHistory(tester);

      await tester.tap(find.text('VER DETALLE'));
      await settleUi(tester);

      final dialog = find.byKey(const Key('history_detail_dialog'));
      expect(dialog, findsOneWidget);
      Finder inDialog(String text) =>
          find.descendant(of: dialog, matching: find.text(text));
      expect(inDialog('3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10'), findsOneWidget);
      expect(inDialog('8f14e45f-ceea-4d3c-b4e2-2f4b3c9a1d77'), findsOneWidget);
      expect(inDialog('Tablet Tolva 01'), findsOneWidget);
      expect(inDialog('384-729-142'), findsOneWidget);
      expect(inDialog('09/12/2026 07:00:00 (UTC−03:00)'), findsOneWidget);
      expect(inDialog('09/12/2026 07:01:00 (UTC−03:00)'), findsOneWidget);
      expect(inDialog('09/12/2026 07:16:00 (UTC−03:00)'), findsOneWidget);
      expect(inDialog('15 min'), findsOneWidget);
      expect(inDialog('Sistema'), findsOneWidget);
      expect(inDialog(kSystemCloseNote), findsOneWidget);
      // A technician does not see the technician block.
      expect(inDialog('TÉCNICO'), findsNothing);
      // Nothing that reconnects to a closed assistance.
      expect(find.textContaining('CONECTAR'), findsNothing);
      expect(find.textContaining('INICIAR'), findsNothing);
      expect(remoteSessions.loadedIds, isEmpty);

      await tester.tap(find.byKey(const Key('history_detail_close')));
      await settleUi(tester);
      expect(dialog, findsNothing);
    });

    testWidgets('admin detail names the technician and filters by them', (
      tester,
    ) async {
      auth.checkStatusResponse = adminSession;
      history.responder = (_) => Success(
        buildHistoryPage([
          buildHistoryEntry(
            technicianId: otherHistoryTechnicianId,
            technicianName: 'Bruno Díaz',
          ),
        ]),
      );
      await pumpConsole(tester);
      await openHistory(tester);
      await tester.tap(find.text('VER DETALLE'));
      await settleUi(tester);

      final dialog = find.byKey(const Key('history_detail_dialog'));
      expect(
        find.descendant(of: dialog, matching: find.text('Bruno Díaz')),
        findsOneWidget,
      );
      // Another technician's session: still no GET /remote-sessions/:id.
      expect(remoteSessions.loadedIds, isEmpty);

      await tester.tap(
        find.byKey(const Key('history_detail_filter_technician')),
      );
      await settleUi(tester);
      expect(history.requests.last.technicianId, otherHistoryTechnicianId);
    });

    testWidgets('filter by the device of a row', (tester) async {
      history.responder = (_) =>
          Success(buildHistoryPage([buildHistoryEntry()]));
      await pumpConsole(tester);
      await openHistory(tester);
      await tester.tap(find.text('VER DETALLE'));
      await settleUi(tester);

      await tester.tap(find.byKey(const Key('history_detail_filter_device')));
      await settleUi(tester);

      expect(history.requests.last.deviceId, historyDeviceId);
      expect(
        find.byKey(const Key('history_device_filter_chip')),
        findsOneWidget,
      );
    });
  });

  group('errors', () {
    testWidgets('500 offers REINTENTAR, which reads again', (tester) async {
      history.responder = (_) => const Failed(ServerFailure());
      await pumpConsole(tester);
      await openHistory(tester);

      expect(
        find.text('El servidor no pudo leer el historial en este momento.'),
        findsOneWidget,
      );
      history.responder = (_) =>
          Success(buildHistoryPage(buildHistoryEntries(1)));
      await tester.tap(find.text('REINTENTAR'));
      await settleUi(tester);

      expect(find.text('VER DETALLE'), findsOneWidget);
      expect(history.requests, hasLength(2));
    });

    testWidgets('timeout and network errors keep the session', (tester) async {
      history.responder = (_) => const Failed(TimeoutFailure());
      await pumpConsole(tester);
      await openHistory(tester);

      expect(find.textContaining('tardó demasiado'), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);

      history.responder = (_) => const Failed(NetworkFailure());
      await tester.tap(find.text('REINTENTAR'));
      await settleUi(tester);
      expect(find.textContaining('No se pudo conectar'), findsOneWidget);
      expect(storage.token, isNotNull);
    });

    testWidgets('401 signs out through the usual path', (tester) async {
      history.responder = (_) => const Failed(AuthFailure());
      await pumpConsole(tester);
      await openHistory(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(storage.token, isNull);
    });
  });

  group('lifecycle', () {
    testWidgets('logout during a read: the late answer goes nowhere', (
      tester,
    ) async {
      history.holdRequests = true;
      await pumpConsole(tester);
      await openHistory(tester);

      await tester.tap(find.byKey(const Key('logout_button')));
      await settleUi(tester);
      expect(find.byType(LoginPage), findsOneWidget);

      history.complete(0, Success(buildHistoryPage(buildHistoryEntries(3))));
      await settleUi(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('VER DETALLE'), findsNothing);
    });

    testWidgets('revoked while reading, then reactivated and signed in again', (
      tester,
    ) async {
      history.holdRequests = true;
      await pumpConsole(tester);
      await openHistory(tester);

      // Administrative revocation: the socket is closed by the server and the
      // session no longer verifies.
      auth.checkStatusError = unauthorized;
      realtime.emitServerDisconnected();
      await settleUi(tester);
      expect(find.byType(LoginPage), findsOneWidget);

      history.complete(0, Success(buildHistoryPage(buildHistoryEntries(3))));
      await settleUi(tester);
      expect(tester.takeException(), isNull);

      // Reactivated: a new login starts from an empty, fresh history.
      auth
        ..checkStatusError = null
        ..loginResponse = technicianSession;
      history.holdRequests = false;
      history.responder = (_) =>
          Success(buildHistoryPage(buildHistoryEntries(1, offset: 9)));
      await tester.enterText(
        find.byKey(const Key('login_email_field')),
        'tecnico@example.com',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'Abc123',
      );
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await settleUi(tester);
      realtime.emitConnected();
      await settleUi(tester);

      expect(historySection(), findsNothing);
      await openHistory(tester);
      expect(find.text('Tablet 9'), findsOneWidget);
      expect(find.text('Tablet 0'), findsNothing);
      expect(history.requests, hasLength(2));
    });
  });

  group('with an assistance running', () {
    void withActiveSession() {
      remoteSessions.current = buildRemoteSession(
        status: RemoteSessionStatus.active,
        connectedAt: DateTime.utc(2026, 3, 11, 9, 35),
      );
    }

    testWidgets('the history never ends nor unmounts the assistance', (
      tester,
    ) async {
      withActiveSession();
      await pumpConsole(tester);
      expect(
        find.byKey(const Key('active_assistance_section')),
        findsOneWidget,
      );
      final closedPeersBefore = peers.sessions
          .where((session) => session.isClosed)
          .length;

      await openHistory(tester);

      expect(
        find.byKey(const Key('history_live_assistance_notice')),
        findsOneWidget,
      );
      // Still mounted behind the history, only not painted.
      expect(
        find.byKey(const Key('active_assistance_section'), skipOffstage: false),
        findsOneWidget,
      );
      expect(remoteSessions.closedIds, isEmpty);
      expect(
        peers.sessions.where((session) => session.isClosed).length,
        closedPeersBefore,
      );
      expect(
        renderers.created.where((renderer) => renderer.isDisposed),
        isEmpty,
      );

      await tester.tap(find.byKey(const Key('history_back_to_assistance')));
      await settleUi(tester);
      expect(
        find.byKey(const Key('active_assistance_section')),
        findsOneWidget,
      );
      expect(find.text('FINALIZAR ASISTENCIA'), findsOneWidget);
      expect(remoteSessions.closedIds, isEmpty);
    });

    testWidgets('FINALIZAR still works after a visit, and the history '
        'is re-read once when shown again', (tester) async {
      withActiveSession();
      await pumpConsole(tester);
      await openHistory(tester);
      await openPanel(tester);
      expect(history.requests, hasLength(1));

      await tester.tap(find.byKey(const Key('close_remote_session_button')));
      await settleUi(tester);
      expect(remoteSessions.closedIds, [remoteSessionId]);
      // Hidden: not read now, only marked.
      expect(history.requests, hasLength(1));

      await openHistory(tester);
      expect(history.requests, hasLength(2));
      expect(
        find.byKey(const Key('history_live_assistance_notice')),
        findsNothing,
      );

      await openPanel(tester);
      await openHistory(tester);
      expect(history.requests, hasLength(2));
    });

    testWidgets('a close by the tablet while the history is open re-reads '
        'it once, even if the notice is repeated', (tester) async {
      withActiveSession();
      await pumpConsole(tester);
      await openHistory(tester);
      expect(history.requests, hasLength(1));

      remoteSessions.closedElsewhere(RemoteSessionEndedBy.device);
      realtime
        ..emitRemoteSessionClosed(remoteSessionId, endedBy: 'DEVICE')
        ..emitRemoteSessionClosed(remoteSessionId, endedBy: 'DEVICE');
      await settleUi(tester);

      expect(history.requests, hasLength(2));
      expect(
        find.byKey(const Key('history_live_assistance_notice')),
        findsNothing,
      );
    });
  });

  group('responsive', () {
    for (final size in const [
      Size(1600, 1000),
      Size(1000, 900),
      Size(420, 900),
    ]) {
      testWidgets('nothing overflows at ${size.width.toInt()} px', (
        tester,
      ) async {
        auth.checkStatusResponse = adminSession;
        history.responder = (_) => Success(
          buildHistoryPage([
            buildHistoryEntry(
              deviceName:
                  'Tablet con un nombre larguísimo que no cabe en ninguna '
                  'columna de la tabla',
              technicianName: 'Técnica con un nombre también muy largo',
            ),
            ...buildHistoryEntries(4, offset: 1),
          ], total: 45),
        );
        await pumpConsole(tester, size: size);
        await openHistory(tester);

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(
            Key(size.width < 1000 ? 'history_cards' : 'history_table'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('VER DETALLE').first);
        await settleUi(tester);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('history_detail_dialog')), findsOneWidget);
      });
    }
  });
}
