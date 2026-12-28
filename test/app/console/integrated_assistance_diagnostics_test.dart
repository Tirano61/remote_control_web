import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/composition_root.dart';
import 'package:remote_control_web/app/remote_control_app.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/devices/domain/entities/device_diagnostics.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_page.dart';
import 'package:remote_control_web/features/signaling/data/technician_signaling_client_impl.dart';
import 'package:remote_control_web/features/support/domain/entities/support_request_status.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';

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

/// WEB Prompt 34: the journey validated on the T10A, as one widget test.
///
/// A real ACTIVE assistance on a tablet, with video and control: the
/// technician opens the PANEL, the detail of **that same** tablet, refreshes
/// while the tablet has published a new battery level, opens the HISTORIAL,
/// comes back to the detail and to the assistance, and finally ends it. The
/// assistance must come out of it exactly as it went in — one peer connection,
/// one renderer, one join, one negotiation, the control still usable — and
/// every read must be the one the screen asked for, no more.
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

  DeviceDiagnostics published(int battery) => DeviceDiagnostics(
    appVersion: '1.4.34',
    appBuildNumber: '434',
    batteryLevel: battery,
    isCharging: true,
    reportedAt: DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
  );

  setUp(() {
    auth = FakeAuthRemoteDataSource()..checkStatusResponse = technicianSession;
    storage = InMemoryUserTokenStorage()..token = 'stored-user-jwt';
    devices = FakeDeviceRepository()
      ..devices = [
        buildDevice(name: 'T10A P34 prueba', diagnostics: published(100)),
      ];
    supportRequests = FakeSupportRequestRepository()
      ..requests = [
        buildSupportRequest(
          status: SupportRequestStatus.accepted,
          technician: technicianId,
          assignedAt: DateTime.utc(2026, 12, 14, 14, 33),
          respondedAt: DateTime.utc(2026, 12, 14, 14, 34),
        ),
      ];
    remoteSessions = FakeRemoteSessionRepository()
      ..current = buildRemoteSession(
        status: RemoteSessionStatus.active,
        connectedAt: DateTime.utc(2026, 12, 14, 14, 34, 44),
      );
    history = FakeRemoteSessionHistoryRepository()
      ..responder = (request) => Success(
        RemoteSessionHistoryPage(
          items: const [],
          page: request.page,
          limit: request.limit,
          total: 0,
          totalPages: 0,
        ),
      );
    realtime = FakeTechnicianRealtimeClient()..peerJoinedOnJoin = true;
    peers = FakeWebRtcPeerClient();
    renderers = FakeRemoteVideoRendererFactory();
  });

  Future<void> settleUi(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  /// Signs in with the assistance running and brings it to video and control,
  /// the way the T10A did: the offer delivered, ICE connected, the control
  /// channel open, the screen track received and its first frames decoded.
  Future<void> pumpWorkingAssistance(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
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
    realtime.answerRelayAck({
      'delivered': true,
      'remoteSessionId': remoteSessionId,
    });
    await settleUi(tester);
    peers.last
      ..emitPeerState(WebRtcPeerConnectionState.connected)
      ..emitControlChannelState(WebRtcDataChannelState.open)
      ..emitRemoteVideoTrack();
    await settleUi(tester);
    renderers.last.reportVideoAspectRatio(1200 / 1920);
    await settleUi(tester);
  }

  Finder detail() => find.byKey(const Key('device_detail_scroll_view'));

  Finder inDetail(Finder finder) =>
      find.descendant(of: detail(), matching: finder);

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await settleUi(tester);
    await tester.tap(finder);
    await settleUi(tester);
  }

  /// The row of the tablet sits under the assistance and is built only once
  /// scrolled to, like in the browser.
  Future<void> openDetail(WidgetTester tester) async {
    final button = find.byKey(const ValueKey('device_open_detail_$deviceId'));
    await tester.dragUntilVisible(
      button,
      find.byKey(const Key('console_scroll_view')),
      const Offset(0, -300),
    );
    await settleUi(tester);
    await tapVisible(tester, button);
  }

  Future<void> sendHome(WidgetTester tester) =>
      tapVisible(tester, find.byKey(const Key('remote_home_button')));

  int offers() => realtime.emittedSignaling
      .where((emission) => emission.event == 'webrtc:offer')
      .length;

  testWidgets('PANEL, FICHA, ACTUALIZAR, HISTORIAL and back keep the one '
      'assistance, and the refresh shows what the tablet published', (
    tester,
  ) async {
    await pumpWorkingAssistance(tester);
    expect(find.byKey(const Key('active_assistance_section')), findsOneWidget);
    expect(
      find.byKey(const Key('fake_remote_video_remote-screen-0')),
      findsOneWidget,
    );

    await sendHome(tester);
    expect(peers.last.sentRemoteControlCommands, hasLength(1));

    final peerCount = peers.sessions.length;
    final rendererCount = renderers.created.length;
    final joins = realtime.joinedSessionIds.length;
    final offersBefore = offers();
    final deviceReads = devices.loadCount;
    final queueReads = supportRequests.loadCount;
    final currentReads = remoteSessions.currentCount;

    // The tablet publishes 90 % during the assistance. Nothing announces it.
    devices.devices = [
      buildDevice(name: 'T10A P34 prueba', diagnostics: published(90)),
    ];

    // FICHA of the very device under assistance: no device read.
    await openDetail(tester);
    expect(detail(), findsOneWidget);
    expect(inDetail(find.textContaining('100\u00a0%')), findsWidgets);
    expect(devices.loadCount, deviceReads);
    expect(history.requests, hasLength(1));

    // ACTUALIZAR reads the backend: the stored 90 %, nothing else.
    await tapVisible(tester, find.byKey(const Key('console_refresh_button')));
    expect(devices.loadCount, deviceReads + 1);
    expect(supportRequests.loadCount, queueReads + 1);
    expect(remoteSessions.currentCount, currentReads);
    expect(inDetail(find.textContaining('90\u00a0%')), findsWidgets);
    expect(inDetail(find.textContaining('100\u00a0%')), findsNothing);

    // HISTORIAL, then back to the detail, then to the assistance.
    await tapVisible(tester, find.byKey(const Key('console_nav_history')));
    expect(
      find.byKey(const Key('history_live_assistance_notice')),
      findsOneWidget,
    );
    await tapVisible(tester, find.byKey(const Key('console_nav_panel')));
    expect(detail(), findsOneWidget);
    await tapVisible(
      tester,
      find.byKey(const ValueKey('detail_view_assistance_$deviceId')),
    );
    expect(detail(), findsNothing);
    expect(find.byKey(const Key('active_assistance_section')), findsOneWidget);

    // The assistance went through all of it untouched.
    expect(peers.sessions, hasLength(peerCount));
    expect(peers.sessions.where((session) => session.isClosed), isEmpty);
    expect(renderers.created, hasLength(rendererCount));
    expect(renderers.created.where((renderer) => renderer.isDisposed), isEmpty);
    expect(realtime.joinedSessionIds, hasLength(joins));
    expect(offers(), offersBefore);
    expect(remoteSessions.closedIds, isEmpty);
    expect(remoteSessions.createdSupportRequestIds, isEmpty);
    expect(
      find.byKey(const Key('fake_remote_video_remote-screen-0')),
      findsOneWidget,
    );

    // And the control channel still carries commands, on the same peer.
    await sendHome(tester);
    expect(peers.sessions, hasLength(peerCount));
    expect(peers.last.sentRemoteControlCommands, hasLength(2));

    // The board row shows the refreshed value too.
    expect(find.textContaining('90\u00a0%'), findsWidgets);
  });

  testWidgets('moving around repeatedly adds no listener: one presence event '
      'is still exactly one GET /devices and one GET /support-requests', (
    tester,
  ) async {
    await pumpWorkingAssistance(tester);
    final peerCount = peers.sessions.length;

    for (var i = 0; i < 3; i++) {
      await openDetail(tester);
      await tapVisible(tester, find.byKey(const Key('console_nav_history')));
      await tapVisible(tester, find.byKey(const Key('console_nav_panel')));
      await tapVisible(
        tester,
        find.byKey(const ValueKey('detail_view_assistance_$deviceId')),
      );
    }

    final deviceReads = devices.loadCount;
    final queueReads = supportRequests.loadCount;
    realtime.emitDevicePresenceUpdated(deviceId);
    await settleUi(tester);

    expect(devices.loadCount, deviceReads + 1);
    expect(supportRequests.loadCount, queueReads + 1);
    expect(peers.sessions, hasLength(peerCount));
    expect(realtime.joinedSessionIds, hasLength(1));
  });

  testWidgets('FINALIZAR after the journey closes once, releases the peer and '
      'the renderer, and the history shows it when opened', (tester) async {
    await pumpWorkingAssistance(tester);
    await openDetail(tester);
    await tapVisible(tester, find.byKey(const Key('console_nav_history')));
    await tapVisible(tester, find.byKey(const Key('console_nav_panel')));
    await tapVisible(
      tester,
      find.byKey(const ValueKey('detail_view_assistance_$deviceId')),
    );
    final historyReads = history.requests.length;

    history.responder = (request) => Success(
      RemoteSessionHistoryPage(
        items: [
          buildHistoryEntry(
            id: remoteSessionId,
            deviceId: deviceId,
            deviceName: 'T10A P34 prueba',
            activeDurationSeconds: 1310,
          ),
        ],
        page: request.page,
        limit: request.limit,
        total: 1,
        totalPages: 1,
      ),
    );

    await tapVisible(
      tester,
      find.byKey(const Key('close_remote_session_button')),
    );

    expect(remoteSessions.closedIds, [remoteSessionId]);
    expect(peers.sessions.every((session) => session.isClosed), isTrue);
    expect(renderers.created.every((renderer) => renderer.isDisposed), isTrue);
    expect(find.byKey(const Key('active_assistance_section')), findsNothing);
    // Hidden history: marked, not read yet.
    expect(history.requests, hasLength(historyReads));

    await tapVisible(tester, find.byKey(const Key('console_nav_history')));
    expect(history.requests, hasLength(historyReads + 1));
    expect(find.textContaining('21 min 50 s'), findsWidgets);
    expect(
      find.byKey(const Key('history_live_assistance_notice')),
      findsNothing,
    );
  });
}
