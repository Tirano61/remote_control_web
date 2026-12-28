import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/composition_root.dart';
import 'package:remote_control_web/app/console/device_detail/device_detail_cubit.dart';
import 'package:remote_control_web/app/console/device_detail/widgets/device_detail_view.dart';
import 'package:remote_control_web/app/remote_control_app.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/core/presentation/widgets/presence_indicator.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_ended_by.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_page.dart';
import 'package:remote_control_web/features/remote_session_history/presentation/bloc/remote_session_history_bloc.dart';
import 'package:remote_control_web/features/remote_session_history/presentation/widgets/device_history_section.dart';
import 'package:remote_control_web/features/signaling/data/technician_signaling_client_impl.dart';
import 'package:remote_control_web/features/support/domain/entities/support_request_status.dart';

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
const String otherTechnicianId = '99999999-8888-7777-6666-555555555555';

/// WEB Prompt 31: the detail of a device and its interventions.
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
    devices = FakeDeviceRepository()
      ..devices = [
        buildDevice(name: 'Tablet Tolva', publicId: '132-491-092'),
        buildDevice(
          id: deviceB,
          name: 'Bodega Norte',
          publicId: '384-729-142',
          manufacturer: 'Samsung',
          model: 'SM-X210',
          androidVersion: '13',
          isOnline: false,
        ),
      ];
    supportRequests = FakeSupportRequestRepository();
    remoteSessions = FakeRemoteSessionRepository();
    history = FakeRemoteSessionHistoryRepository();
    realtime = FakeTechnicianRealtimeClient();
    peers = FakeWebRtcPeerClient();
    renderers = FakeRemoteVideoRendererFactory();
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

  Finder detail() => find.byKey(const Key('device_detail_scroll_view'));

  Finder inDetail(Finder finder) =>
      find.descendant(of: detail(), matching: finder);

  Finder board() => find.byKey(const Key('console_scroll_view'));

  Future<void> openDetail(WidgetTester tester, String id) async {
    final button = find.byKey(ValueKey('device_open_detail_$id'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await settleUi(tester);
  }

  Future<void> tapInDetail(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await settleUi(tester);
  }

  Future<void> backToPanel(WidgetTester tester) =>
      tapInDetail(tester, find.byKey(const Key('device_detail_back')));

  String? detailName(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('device_detail_name'))).data;

  bool detailOnline(WidgetTester tester) => tester
      .widget<PresenceIndicator>(
        find.byKey(const Key('device_detail_presence')),
      )
      .isOnline;

  String fieldValue(WidgetTester tester, String key) => tester
      .widget<SelectableText>(find.byKey(Key('device_detail_field_$key')))
      .data!;

  /// [count] rows of this device, from [technicians] in turn.
  void answerRowsOf(
    String id, {
    int total = 3,
    List<(String, String)> technicians = const [
      (historyTechnicianId, 'Ana Torres'),
    ],
  }) {
    history.responder = (request) {
      final remaining = total - (request.page - 1) * request.limit;
      final count = remaining.clamp(0, request.limit);
      final offset = (request.page - 1) * request.limit;
      return Success(
        RemoteSessionHistoryPage(
          items: [
            for (var i = offset; i < offset + count; i++)
              buildHistoryEntry(
                id: '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
                createdAt: DateTime.utc(
                  2026,
                  12,
                  9,
                  10,
                ).subtract(Duration(hours: i)),
                deviceId: id,
                publicId: '132-491-092',
                deviceName: 'Tablet Tolva',
                technicianId: technicians[i % technicians.length].$1,
                technicianName: technicians[i % technicians.length].$2,
              ),
          ],
          page: request.page,
          limit: request.limit,
          total: total,
          totalPages: (total / request.limit).ceil(),
        ),
      );
    };
  }

  void acceptedByMe({String onDevice = deviceId, String id = requestId}) {
    supportRequests.requests = [
      buildSupportRequest(
        id: id,
        onDevice: onDevice,
        status: SupportRequestStatus.accepted,
        technician: technicianId,
        assignedAt: DateTime.utc(2026, 3, 11, 9, 31),
        respondedAt: DateTime.utc(2026, 3, 11, 9, 32),
      ),
    ];
  }

  void activeAssistance({String onDevice = deviceId}) {
    acceptedByMe(
      onDevice: onDevice,
      id: onDevice == deviceId ? requestId : requestB,
    );
    remoteSessions.current = buildRemoteSession(
      supportRequestId: onDevice == deviceId ? requestId : requestB,
      status: RemoteSessionStatus.active,
      connectedAt: DateTime.utc(2026, 3, 11, 9, 34),
      device: onDevice == deviceId
          ? null
          : buildRemoteSessionDevice(
              id: deviceB,
              publicId: '384-729-142',
              name: 'Bodega Norte',
            ),
    );
  }

  group('1. opening from the panel', () {
    testWidgets('VER FICHA opens the detail; the panel stays mounted', (
      tester,
    ) async {
      await pumpConsole(tester);
      expect(detail(), findsNothing);

      await openDetail(tester, deviceId);

      expect(detail(), findsOneWidget);
      expect(board(), findsNothing);
      expect(
        find.byKey(const Key('console_scroll_view'), skipOffstage: false),
        findsOneWidget,
      );
      expect(detailName(tester), 'Tablet Tolva');
      // The switch still says Panel: the detail is part of it.
      final switcher = tester.widget<SegmentedButton<Object>>(
        find.byKey(const Key('console_destination_switch')),
      );
      expect(switcher.selected.single.toString(), contains('panel'));
    });

    testWidgets('tapping the row opens it, its action does not', (
      tester,
    ) async {
      supportRequests.requests = [buildSupportRequest()];
      await pumpConsole(tester);

      // The action button keeps its own tap: it assigns, nothing more.
      await tester.tap(
        find.byKey(const ValueKey('board_assign_button_$requestId')),
      );
      await settleUi(tester);
      expect(supportRequests.assignedIds, [requestId]);
      expect(detail(), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('device_board_tile_$deviceB')),
          matching: find.text('Bodega Norte'),
        ),
      );
      await settleUi(tester);
      expect(detail(), findsOneWidget);
      expect(detailName(tester), 'Bodega Norte');
    });
  });

  group('2-6. identification', () {
    testWidgets('2. ONLINE: presence, and no action granted by it', (
      tester,
    ) async {
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(detailOnline(tester), isTrue);
      expect(
        inDetail(find.textContaining('no autoriza el control remoto')),
        findsOneWidget,
      );
      expect(inDetail(find.text('Sin solicitud de asistencia')), findsOne);
      expect(inDetail(find.byType(FilledButton)), findsNothing);
      expect(inDetail(find.text('VER ASISTENCIA')), findsNothing);
    });

    testWidgets('3. OFFLINE: history reachable, the request not takeable', (
      tester,
    ) async {
      supportRequests.requests = [
        buildSupportRequest(onDevice: deviceB, isDeviceOnline: false),
      ];
      answerRowsOf(deviceB, total: 2);
      await pumpConsole(tester);
      await openDetail(tester, deviceB);

      expect(detailOnline(tester), isFalse);
      expect(
        inDetail(find.text('Sin conexión con el servidor.')),
        findsOneWidget,
      );
      final take = tester.widget<FilledButton>(
        find.byKey(const ValueKey('detail_assign_button_$requestId')),
      );
      expect(take.onPressed, isNull);
      expect(
        inDetail(find.textContaining('no puede tomarse hasta que vuelva')),
        findsOneWidget,
      );
      expect(inDetail(find.text('VER DETALLE')), findsNWidgets(2));
      expect(history.requests.single.deviceId, deviceB);
    });

    testWidgets('4. a device without a name is named by its public id', (
      tester,
    ) async {
      devices.devices = [buildDevice(name: null)];
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(
        tester.widget<Text>(find.byKey(const Key('device_detail_name'))).data,
        'Sin nombre asignado',
      );
      expect(
        tester
            .widget<SelectableText>(
              find.byKey(const Key('device_detail_public_id')),
            )
            .data,
        '132-491-092',
      );
      expect(fieldValue(tester, 'name'), 'Sin nombre asignado');
    });

    testWidgets('5. manufacturer, model, Android; nothing invented', (
      tester,
    ) async {
      devices.devices = [
        buildDevice(manufacturer: null, androidVersion: null, appVersion: null),
        devices.devices[1],
      ];
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(fieldValue(tester, 'manufacturer'), 'No informado');
      expect(fieldValue(tester, 'model'), 'SKY_PAD10MAX');
      expect(fieldValue(tester, 'android'), 'No informada');
      expect(fieldValue(tester, 'app_version'), 'No informada');
      expect(fieldValue(tester, 'internal_id'), deviceId);
      // `updatedAt` is never presented as the last connection: without
      // presence timestamps they read "No disponible", not the record change.
      expect(fieldValue(tester, 'last_connected'), 'No disponible');
      expect(fieldValue(tester, 'last_disconnected'), 'No disponible');
      expect(fieldValue(tester, 'updated_at'), '11/03/2026 06:20');
      expect(
        inDetail(find.textContaining('no indica conexión ni actividad')),
        findsOneWidget,
      );

      await backToPanel(tester);
      await openDetail(tester, deviceB);
      expect(fieldValue(tester, 'manufacturer'), 'Samsung');
      expect(fieldValue(tester, 'model'), 'SM-X210');
      expect(fieldValue(tester, 'android'), 'Android 13');
      expect(inDetail(find.text('Samsung SM-X210')), findsOneWidget);
    });

    testWidgets('6. the public id is copied as is', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      await tapInDetail(
        tester,
        find.byKey(const Key('device_detail_copy_public_id')),
      );

      expect(copied, '132-491-092');
      expect(find.text('ID 132-491-092 copiado'), findsOneWidget);
    });
  });

  group('7-13. assistance state and actions', () {
    testWidgets('7. no request', (tester) async {
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(find.byKey(const Key('device_detail_no_request')), findsOneWidget);
      expect(find.byKey(const Key('device_detail_request')), findsNothing);
    });

    testWidgets('8. a pending request is taken from the detail', (
      tester,
    ) async {
      supportRequests.requests = [buildSupportRequest()];
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(inDetail(find.text('SOLICITA ASISTENCIA')), findsOneWidget);
      expect(inDetail(find.text('Esperando técnico')), findsOneWidget);

      await tapInDetail(
        tester,
        find.byKey(const ValueKey('detail_assign_button_$requestId')),
      );

      // The existing assignment, with no technician id of the client's.
      expect(supportRequests.assignedIds, [requestId]);
      expect(inDetail(find.text('ESPERANDO AL USUARIO')), findsOneWidget);
      expect(
        inDetail(find.text('Esperando autorización del usuario')),
        findsOneWidget,
      );
      expect(inDetail(find.byType(FilledButton)), findsNothing);
    });

    testWidgets('9. an accepted request starts the assistance from here', (
      tester,
    ) async {
      acceptedByMe();
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(inDetail(find.text('AUTORIZADA')), findsOneWidget);
      await tapInDetail(
        tester,
        find.byKey(const ValueKey('detail_start_assistance_$requestId')),
      );

      expect(remoteSessions.createdSupportRequestIds, [requestId]);
      expect(inDetail(find.text('CONECTANDO')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('detail_view_assistance_$deviceId')),
        findsOneWidget,
      );
    });

    testWidgets('10. a request of another technician offers nothing', (
      tester,
    ) async {
      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.accepted,
          technician: otherTechnicianId,
        ),
      ];
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(inDetail(find.text('CON OTRO TÉCNICO')), findsOneWidget);
      expect(inDetail(find.text('Atendida por Ana Torres.')), findsOneWidget);
      expect(inDetail(find.byType(FilledButton)), findsNothing);
      expect(inDetail(find.byType(OutlinedButton)), findsNothing);
    });

    testWidgets('11. a CONNECTING session', (tester) async {
      acceptedByMe();
      remoteSessions.current = buildRemoteSession();
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(inDetail(find.text('CONECTANDO')), findsOneWidget);
      expect(inDetail(find.text('EN ASISTENCIA')), findsNothing);
      expect(
        find.byKey(const ValueKey('detail_view_assistance_$deviceId')),
        findsOneWidget,
      );
    });

    testWidgets('12. an ACTIVE session; VER ASISTENCIA goes back to it', (
      tester,
    ) async {
      activeAssistance();
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(inDetail(find.text('EN ASISTENCIA')), findsOneWidget);
      // Its own assistance needs no "back to the assistance" notice.
      expect(
        find.byKey(const Key('device_detail_live_assistance_notice')),
        findsNothing,
      );

      await tapInDetail(
        tester,
        find.byKey(const ValueKey('detail_view_assistance_$deviceId')),
      );

      expect(detail(), findsNothing);
      expect(
        find.byKey(const Key('active_assistance_section')),
        findsOneWidget,
      );
      expect(remoteSessions.closedIds, isEmpty);
    });

    testWidgets('13. a session the server could not confirm', (tester) async {
      activeAssistance();
      remoteSessions.currentFailureAfterFirstRead = const NetworkFailure();
      await pumpConsole(tester);
      realtime.emitReconnecting();
      await settleUi(tester);
      realtime.emitConnected();
      await settleUi(tester);

      await openDetail(tester, deviceId);

      expect(inDetail(find.text('SIN CONFIRMAR')), findsOneWidget);
      expect(
        inDetail(
          find.text('No se pudo confirmar la asistencia con el servidor.'),
        ),
        findsOneWidget,
      );
    });
  });

  group('14-16. closes and revocation', () {
    testWidgets('14. after FINALIZAR the detail offers nothing to control', (
      tester,
    ) async {
      activeAssistance();
      await pumpConsole(tester);
      await openDetail(tester, deviceId);
      await backToPanel(tester);

      await tester.tap(find.byKey(const Key('close_remote_session_button')));
      await settleUi(tester);
      expect(remoteSessions.closedIds, [remoteSessionId]);
      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.completed,
          technician: technicianId,
        ),
      ];
      realtime.emitSupportRequestUpdated(requestId);
      await settleUi(tester);

      final readsBefore = history.requests.length;
      await openDetail(tester, deviceId);

      expect(inDetail(find.text('EN ASISTENCIA')), findsNothing);
      expect(inDetail(find.text('VER ASISTENCIA')), findsNothing);
      expect(inDetail(find.text('INICIAR ASISTENCIA')), findsNothing);
      // The detail reads its history afresh: the closed session is in it.
      expect(history.requests, hasLength(readsBefore + 1));
    });

    testWidgets('15. a SYSTEM close while the detail is open', (tester) async {
      activeAssistance();
      answerRowsOf(deviceId, total: 1);
      await pumpConsole(tester);
      await openDetail(tester, deviceId);
      expect(history.requests, hasLength(1));

      remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);
      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.completed,
          technician: technicianId,
        ),
      ];
      realtime
        ..emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM')
        ..emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
      await settleUi(tester);

      expect(inDetail(find.text('EN ASISTENCIA')), findsNothing);
      expect(inDetail(find.text('VER ASISTENCIA')), findsNothing);
      expect(inDetail(find.byType(FilledButton)), findsNothing);
      // Re-read once, however many notices.
      expect(history.requests, hasLength(2));
      expect(history.requests.last.deviceId, deviceId);
    });

    testWidgets('16. an administrative revocation of the device', (
      tester,
    ) async {
      activeAssistance();
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      devices.devices = [
        buildDevice(name: 'Tablet Tolva', isActive: false, isOnline: false),
        devices.devices[1],
      ];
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

      expect(detailOnline(tester), isFalse);
      expect(find.byKey(const Key('device_detail_disabled')), findsOneWidget);
      expect(
        find.byKey(const Key('device_detail_disabled_note')),
        findsOneWidget,
      );
      expect(fieldValue(tester, 'active'), 'Deshabilitado');
      expect(inDetail(find.text('EN ASISTENCIA')), findsNothing);
      expect(inDetail(find.byType(FilledButton)), findsNothing);
      expect(inDetail(find.byType(OutlinedButton)), findsNothing);
    });

    testWidgets('16. a revoked technician leaves the detail cleanly', (
      tester,
    ) async {
      activeAssistance();
      await pumpConsole(tester);
      await openDetail(tester, deviceId);
      final cubit = BlocProvider.of<DeviceDetailCubit>(
        tester.element(find.byType(DeviceDetailView)),
      );
      final historyBloc = BlocProvider.of<RemoteSessionHistoryBloc>(
        tester.element(find.byType(DeviceHistorySection)),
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
      expect(cubit.isClosed, isTrue);
      expect(historyBloc.isClosed, isTrue);
      expect(historyBloc.isListening, isFalse);
      expect(storage.token, isNull);
    });

    testWidgets('a device that leaves the list: last data, no action', (
      tester,
    ) async {
      supportRequests.requests = [buildSupportRequest()];
      answerRowsOf(deviceId, total: 1);
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      devices.devices = [devices.devices[1]];
      supportRequests.requests = const [];
      realtime.emitDevicePresenceUpdated(deviceId);
      await settleUi(tester);

      expect(find.byKey(const Key('device_detail_missing')), findsOneWidget);
      expect(
        find.byKey(const Key('device_detail_presence_unknown')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('device_detail_presence')), findsNothing);
      expect(inDetail(find.byType(FilledButton)), findsNothing);
      // Its interventions are still there.
      expect(inDetail(find.text('VER DETALLE')), findsOneWidget);
    });
  });

  group('17-22. history of the device', () {
    testWidgets('17. empty', (tester) async {
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(find.byKey(const Key('device_history_empty')), findsOneWidget);
      expect(
        find.text(
          'Todavía no tienes asistencias finalizadas con este dispositivo.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('18. paged by the backend, never locally', (tester) async {
      answerRowsOf(deviceId, total: 45);
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(
        tester
            .widget<Text>(find.byKey(const Key('history_pagination_summary')))
            .data,
        '1–20 de 45 asistencias · Página 1 de 3',
      );
      expect(inDetail(find.text('VER DETALLE')), findsNWidgets(20));

      await tapInDetail(tester, find.byKey(const Key('history_next_page')));

      expect(history.requests, hasLength(2));
      expect(history.requests.last.page, 2);
      expect(history.requests.last.deviceId, deviceId);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('history_pagination_summary')))
            .data,
        '21–40 de 45 asistencias · Página 2 de 3',
      );
    });

    testWidgets('19. a technician: their own interventions, no technician id', (
      tester,
    ) async {
      answerRowsOf(deviceId, total: 2);
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      final request = history.requests.single;
      expect(request.deviceId, deviceId);
      expect(request.technicianId, isNull);
      expect(
        find.textContaining('Tus asistencias finalizadas con este dispositivo'),
        findsOneWidget,
      );
      expect(inDetail(find.text('Ana Torres')), findsNWidgets(2));
    });

    testWidgets('20. an admin: every technician, still no technician id', (
      tester,
    ) async {
      auth.checkStatusResponse = adminSession;
      answerRowsOf(
        deviceId,
        total: 4,
        technicians: const [
          (historyTechnicianId, 'Ana Torres'),
          (otherHistoryTechnicianId, 'Luis Pérez'),
        ],
      );
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(history.requests.single.technicianId, isNull);
      expect(
        find.textContaining('de todos los técnicos con este dispositivo'),
        findsOneWidget,
      );
      expect(inDetail(find.text('Ana Torres')), findsNWidgets(2));
      expect(inDetail(find.text('Luis Pérez')), findsNWidgets(2));
    });

    testWidgets('21. every read carries deviceId; the full history too', (
      tester,
    ) async {
      answerRowsOf(deviceId, total: 2);
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(history.requests.single.deviceId, deviceId);
      expect(history.requests.single.status, RemoteSessionStatus.closed);

      await tapInDetail(
        tester,
        find.byKey(const Key('device_history_open_full')),
      );

      expect(find.byKey(const Key('history_section')), findsOneWidget);
      expect(history.requests, hasLength(2));
      expect(history.requests.last.deviceId, deviceId);
      expect(
        find.byKey(const Key('history_device_filter_chip')),
        findsOneWidget,
      );
    });

    testWidgets('22. the detail of an intervention, from the row only', (
      tester,
    ) async {
      answerRowsOf(deviceId, total: 1);
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      await tapInDetail(tester, inDetail(find.text('VER DETALLE')));

      expect(find.byKey(const Key('history_detail_dialog')), findsOneWidget);
      // Already this device's history: no "filter by this device".
      expect(
        find.byKey(const Key('history_detail_filter_device')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('history_detail_filter_technician')),
        findsNothing,
      );
      // Never GET /remote-sessions/:id.
      expect(remoteSessions.loadedIds, isEmpty);
    });
  });

  group('23-26. navigation', () {
    testWidgets('23. back to the detail from an intervention and from the '
        'full history', (tester) async {
      answerRowsOf(deviceId, total: 1);
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      await tapInDetail(tester, inDetail(find.text('VER DETALLE')));
      await tester.tap(find.byKey(const Key('history_detail_close')));
      await settleUi(tester);
      expect(find.byKey(const Key('history_detail_dialog')), findsNothing);
      expect(detail(), findsOneWidget);

      await tapInDetail(
        tester,
        find.byKey(const Key('device_history_open_full')),
      );
      expect(detail(), findsNothing);
      final reads = history.requests.length;

      await tester.tap(find.byKey(const Key('console_nav_panel')));
      await settleUi(tester);
      expect(detail(), findsOneWidget);
      expect(detailName(tester), 'Tablet Tolva');
      // Coming back is not a new read.
      expect(history.requests, hasLength(reads));
    });

    testWidgets('24. back to the panel, search and filter as left', (
      tester,
    ) async {
      await pumpConsole(tester);
      await tester.enterText(
        find.byKey(const Key('device_search_field')),
        'Bodega',
      );
      await settleUi(tester);
      await openDetail(tester, deviceB);

      await backToPanel(tester);

      expect(detail(), findsNothing);
      expect(board(), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('device_search_field')))
            .controller!
            .text,
        'Bodega',
      );
      expect(
        find.byKey(const ValueKey('device_board_tile_$deviceId')),
        findsNothing,
      );
    });

    testWidgets('25. another device: nothing of the previous one', (
      tester,
    ) async {
      await pumpConsole(tester);
      await openDetail(tester, deviceId);
      expect(fieldValue(tester, 'public_id'), '132-491-092');

      await backToPanel(tester);
      await openDetail(tester, deviceB);

      expect(detailName(tester), 'Bodega Norte');
      expect(inDetail(find.text('Tablet Tolva')), findsNothing);
      expect(inDetail(find.text('132-491-092')), findsNothing);
      expect(fieldValue(tester, 'public_id'), '384-729-142');
      expect(history.requests.map((request) => request.deviceId), [
        deviceId,
        deviceB,
      ]);
    });

    testWidgets('26. a late answer of the previous device goes nowhere', (
      tester,
    ) async {
      history.holdRequests = true;
      await pumpConsole(tester);
      await openDetail(tester, deviceId);
      final firstBloc = BlocProvider.of<RemoteSessionHistoryBloc>(
        tester.element(find.byType(DeviceHistorySection)),
      );
      await backToPanel(tester);
      await openDetail(tester, deviceB);

      history.complete(
        1,
        Success(
          buildHistoryPage([
            buildHistoryEntry(deviceId: deviceB, technicianName: 'Luis B'),
          ]),
        ),
      );
      await settleUi(tester);
      history.complete(
        0,
        Success(
          buildHistoryPage([
            buildHistoryEntry(
              id: '00000000-0000-4000-8000-00000000000a',
              technicianName: 'Técnico de A',
            ),
          ]),
        ),
      );
      await settleUi(tester);

      expect(tester.takeException(), isNull);
      expect(firstBloc.isClosed, isTrue);
      expect(inDetail(find.text('Luis B')), findsOneWidget);
      expect(inDetail(find.text('Técnico de A')), findsNothing);
    });
  });

  group('27-30. errors', () {
    testWidgets('27. 403 stays in the history block', (tester) async {
      history.responder = (_) => const Failed(
        ForbiddenFailure('No tienes permisos para consultar este historial.'),
      );
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(inDetail(find.textContaining('Acceso denegado')), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(storage.token, isNotNull);
      // The rest of the detail is still there.
      expect(find.byKey(const Key('device_detail_status')), findsOneWidget);
    });

    testWidgets('28. 401 signs out', (tester) async {
      history.responder = (_) => const Failed(AuthFailure());
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(storage.token, isNull);
    });

    testWidgets('29. 503 keeps the session; REINTENTAR reads again', (
      tester,
    ) async {
      history.responder = (_) => const Failed(ServerFailure());
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(
        inDetail(
          find.text('El servidor no pudo leer el historial en este momento.'),
        ),
        findsOneWidget,
      );
      expect(storage.token, isNotNull);

      answerRowsOf(deviceId, total: 1);
      await tapInDetail(tester, inDetail(find.text('REINTENTAR')));
      expect(history.requests, hasLength(2));
      expect(inDetail(find.text('VER DETALLE')), findsOneWidget);
    });

    testWidgets('30. timeout', (tester) async {
      history.responder = (_) => const Failed(TimeoutFailure());
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(
        inDetail(find.textContaining('tardó demasiado en responder')),
        findsOneWidget,
      );
      expect(find.byType(LoginPage), findsNothing);
    });

    testWidgets('a failed refresh of the devices keeps the last data', (
      tester,
    ) async {
      await pumpConsole(tester);
      await openDetail(tester, deviceId);
      devices.failure = const NetworkFailure();

      realtime.emitDevicePresenceUpdated(deviceId);
      await settleUi(tester);

      expect(
        find.byKey(const Key('device_detail_refresh_failure')),
        findsOneWidget,
      );
      expect(detailOnline(tester), isTrue);
    });
  });

  group('31. responsive', () {
    for (final size in const [
      Size(1600, 1000),
      Size(1000, 900),
      Size(420, 900),
    ]) {
      testWidgets('nothing overflows at ${size.width.toInt()} px', (
        tester,
      ) async {
        auth.checkStatusResponse = adminSession;
        devices.devices = [
          buildDevice(
            name:
                'Tablet con un nombre larguísimo que no cabe en ninguna línea '
                'de la ficha',
          ),
        ];
        supportRequests.requests = [buildSupportRequest()];
        answerRowsOf(deviceId, total: 45);
        await pumpConsole(tester, size: size);
        await openDetail(tester, deviceId);

        expect(tester.takeException(), isNull);
        expect(
          find.byKey(
            Key(
              size.width >= 1400
                  ? 'device_detail_columns'
                  : 'device_detail_stacked',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(
            Key(size.width >= 1000 ? 'history_table' : 'history_cards'),
          ),
          findsOneWidget,
        );

        await tapInDetail(tester, inDetail(find.text('VER DETALLE')).first);
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('history_detail_dialog')), findsOneWidget);
      });
    }

    testWidgets('a resize does not read the history again', (tester) async {
      await pumpConsole(tester);
      await openDetail(tester, deviceId);
      expect(find.byKey(const Key('device_detail_columns')), findsOneWidget);

      tester.view.physicalSize = const Size(700, 1000);
      await settleUi(tester);
      expect(find.byKey(const Key('device_detail_stacked')), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(history.requests, hasLength(1));
    });
  });

  group('32-35. lifecycle and authority', () {
    testWidgets('32. signing out closes the detail and its history', (
      tester,
    ) async {
      history.holdRequests = true;
      await pumpConsole(tester);
      await openDetail(tester, deviceId);
      final cubit = BlocProvider.of<DeviceDetailCubit>(
        tester.element(find.byType(DeviceDetailView)),
      );
      final historyBloc = BlocProvider.of<RemoteSessionHistoryBloc>(
        tester.element(find.byType(DeviceHistorySection)),
      );

      await tester.tap(find.byKey(const Key('logout_button')));
      await settleUi(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(cubit.isClosed, isTrue);
      expect(cubit.isListening, isFalse);
      expect(historyBloc.isClosed, isTrue);

      history.complete(0, Success(buildHistoryPage(buildHistoryEntries(2))));
      await settleUi(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('32. closing the detail closes its history', (tester) async {
      await pumpConsole(tester);
      await openDetail(tester, deviceId);
      final historyBloc = BlocProvider.of<RemoteSessionHistoryBloc>(
        tester.element(find.byType(DeviceHistorySection)),
      );

      await backToPanel(tester);

      expect(historyBloc.isClosed, isTrue);
    });

    testWidgets('33. an assistance on another device runs on untouched', (
      tester,
    ) async {
      activeAssistance(onDevice: deviceB);
      await pumpConsole(tester);
      expect(
        find.byKey(const Key('active_assistance_section')),
        findsOneWidget,
      );
      final peersBefore = peers.sessions.length;

      await openDetail(tester, deviceId);
      expect(
        find.byKey(const Key('device_detail_live_assistance_notice')),
        findsOneWidget,
      );
      expect(inDetail(find.textContaining('Bodega Norte')), findsOneWidget);
      expect(
        find.byKey(const Key('active_assistance_section'), skipOffstage: false),
        findsOneWidget,
      );

      // Moving around never touches the assistance.
      await tester.tap(find.byKey(const Key('console_nav_history')));
      await settleUi(tester);
      await tester.tap(find.byKey(const Key('console_nav_panel')));
      await settleUi(tester);
      expect(detail(), findsOneWidget);

      expect(remoteSessions.closedIds, isEmpty);
      expect(peers.sessions, hasLength(peersBefore));
      expect(peers.sessions.where((session) => session.isClosed), isEmpty);
      expect(renderers.created.where((r) => r.isDisposed), isEmpty);

      await tapInDetail(
        tester,
        find.byKey(const Key('device_detail_back_to_assistance')),
      );
      expect(detail(), findsNothing);
      expect(find.text('FINALIZAR ASISTENCIA'), findsOneWidget);
    });

    testWidgets('34. no action without authority', (tester) async {
      // Online, a request of someone else, and an old closed session of the
      // technician: none of it grants anything.
      supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.accepted,
          technician: otherTechnicianId,
        ),
      ];
      remoteSessions.current = null;
      answerRowsOf(deviceId, total: 1);
      await pumpConsole(tester);
      await openDetail(tester, deviceId);

      expect(inDetail(find.byType(FilledButton)), findsNothing);
      expect(inDetail(find.text('VER ASISTENCIA')), findsNothing);
      expect(inDetail(find.text('INICIAR ASISTENCIA')), findsNothing);
      expect(inDetail(find.text('TOMAR SOLICITUD')), findsNothing);

      // The closed intervention opens read only.
      await tapInDetail(tester, inDetail(find.text('VER DETALLE')));
      expect(find.text('FINALIZAR ASISTENCIA'), findsNothing);
      expect(find.text('INICIAR ASISTENCIA'), findsNothing);

      expect(remoteSessions.createdSupportRequestIds, isEmpty);
      expect(supportRequests.assignedIds, isEmpty);
      expect(peers.sessions, isEmpty);
    });

    testWidgets('35. opening the detail reads its history and nothing else', (
      tester,
    ) async {
      activeAssistance();
      await pumpConsole(tester);
      final devicesBefore = devices.loadCount;
      final queueBefore = supportRequests.loadCount;
      final sessionBefore = remoteSessions.currentCount;

      await openDetail(tester, deviceId);
      // During an assistance: not taken for a change of it.
      expect(history.requests, hasLength(1));

      await tester.tap(find.byKey(const Key('console_nav_history')));
      await settleUi(tester);
      await tester.tap(find.byKey(const Key('console_nav_panel')));
      await settleUi(tester);
      await tapInDetail(
        tester,
        find.byKey(const Key('device_detail_copy_public_id')),
      );

      expect(devices.loadCount, devicesBefore);
      expect(supportRequests.loadCount, queueBefore);
      expect(remoteSessions.currentCount, sessionBefore);
      expect(remoteSessions.loadedIds, isEmpty);
      // One for the detail, one for the general history opened on the way.
      expect(history.requests, hasLength(2));
      expect(
        history.requests.where((request) => request.deviceId == deviceId),
        hasLength(1),
      );
    });
  });
}
