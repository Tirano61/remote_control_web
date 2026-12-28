import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/composition_root.dart';
import 'package:remote_control_web/app/remote_control_app.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_session.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';
import 'package:remote_control_web/features/devices/domain/entities/device_diagnostics.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/signaling/data/technician_signaling_client_impl.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';

import 'auth_test_doubles.dart';
import 'console_test_doubles.dart';
import 'device_administration_test_doubles.dart';
import 'device_applications_test_doubles.dart';
import 'history_test_doubles.dart';
import 'ice_configuration_test_doubles.dart';
import 'realtime_test_doubles.dart';
import 'remote_session_test_doubles.dart';
import 'user_administration_test_doubles.dart';
import 'webrtc_test_doubles.dart';

const String deviceB = '660e8400-e29b-41d4-a716-446655440001';

Finder byKey(String key) => find.byKey(Key(key));

Finder adminRow(String id) => find.byKey(ValueKey('device_admin_row_$id'));

Finder inAdminRow(String id, String text) =>
    find.descendant(of: adminRow(id), matching: find.textContaining(text));

bool isButtonEnabled(WidgetTester tester, String key) =>
    tester.widget<ButtonStyleButton>(byKey(key)).enabled;

UserSession sessionWith(List<UserRole> roles) => buildSession(
  user: buildUser(id: technicianId, fullName: 'Ana Torres', roles: roles),
  token: 'admin-jwt',
);

/// The whole console over fakes, signed in as an `admin`, with two devices: one
/// that is online and was activated, and one that never connected.
class AdministrationConsole {
  AdministrationConsole() {
    administration = FakeDeviceAdministrationRepository(devices);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
  }

  final FakeAuthRemoteDataSource auth = FakeAuthRemoteDataSource()
    ..checkStatusResponse = sessionWith(const [UserRole.admin]);
  final InMemoryUserTokenStorage storage = InMemoryUserTokenStorage()
    ..token = 'stored-user-jwt';
  final FakeDeviceRepository devices = FakeDeviceRepository()
    ..devices = [
      buildDevice(
        name: 'Tablet Tolva',
        publicId: '132-491-092',
        lastConnectedAt: DateTime.utc(2026, 12, 18, 12, 30),
        lastDisconnectedAt: DateTime.utc(2026, 12, 17, 22, 5),
        diagnostics: DeviceDiagnostics(
          appVersion: '1.4.8',
          appBuildNumber: '48',
          batteryLevel: 78,
          isCharging: true,
          reportedAt: DateTime.utc(2026, 12, 18, 12, 31),
        ),
      ),
      buildDevice(
        id: deviceB,
        name: 'Bodega Norte',
        publicId: '384-729-142',
        manufacturer: 'Samsung',
        model: 'SM-X210',
        isOnline: false,
      ),
    ];
  final FakeDeviceApplicationsRepository applications =
      FakeDeviceApplicationsRepository();
  late final FakeDeviceAdministrationRepository administration;
  final FakeRemoteSessionHistoryRepository history =
      FakeRemoteSessionHistoryRepository();

  /// The signed-in administrator, a technician, and one that was deactivated.
  final FakeUserAdministrationRepository users =
      FakeUserAdministrationRepository([
        buildAdministeredUser(
          id: technicianId,
          email: 'admin@google.com',
          fullName: 'Administrador',
          roles: const [UserRole.admin],
        ),
        buildAdministeredUser(),
        buildAdministeredUser(
          id: juanId,
          email: 'juan@example.com',
          fullName: 'Juan Pérez',
          isActive: false,
        ),
      ]);
  final FakeSupportRequestRepository supportRequests =
      FakeSupportRequestRepository();
  final FakeRemoteSessionRepository remoteSessions =
      FakeRemoteSessionRepository();
  final FakeTechnicianRealtimeClient realtime = FakeTechnicianRealtimeClient();
  final FakeWebRtcPeerClient peers = FakeWebRtcPeerClient();
  final FakeRemoteVideoRendererFactory renderers =
      FakeRemoteVideoRendererFactory();

  /// What reached the clipboard.
  final List<String> copied = [];

  void dispose() => TestDefaultBinaryMessengerBinding
      .instance
      .defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null);

  /// Not `pumpAndSettle`: a live assistance animates forever.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1600, 1300),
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
          deviceApplicationsRepository: applications,
          deviceAdministrationRepository: administration,
          userAdministrationRepository: users,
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
    await settle(tester);
    realtime.emitConnected();
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(byKey(key));
    await tester.pump();
    await tester.tap(byKey(key));
    await settle(tester);
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1600, 1300),
  }) async {
    await pump(tester, size: size);
    await tap(tester, 'console_nav_administration');
  }

  Future<void> openUsers(
    WidgetTester tester, {
    Size size = const Size(1600, 1300),
  }) async {
    await open(tester, size: size);
    await tap(tester, 'administration_area_users');
  }

  /// Opens the menu of a row and picks [action], a `DeviceAdminAction` name.
  Future<void> choose(
    WidgetTester tester,
    String action, {
    String id = deviceId,
  }) async {
    await tap(tester, 'admin_menu_$id');
    await tap(tester, 'admin_${action}_$id');
  }

  Future<void> type(WidgetTester tester, DeviceField field, String text) async {
    await tester.enterText(byKey('device_form_${field.name}'), text);
    await tester.pump();
  }

  /// Another request of the console is answered `401`: expired, or revoked.
  Future<void> rejectSession(WidgetTester tester) async {
    devices.failure = const AuthFailure();
    realtime.emitDevicePresenceUpdated(deviceB);
    await settle(tester);
  }

  /// A live assistance of this user on [deviceId], as `GET
  /// /remote-sessions/current` answers it. Call it before [pump].
  void holdAssistance() {
    realtime.peerJoinedOnJoin = true;
    remoteSessions.current = buildRemoteSession(
      status: RemoteSessionStatus.active,
      connectedAt: DateTime.utc(2026, 12, 18, 12, 34),
      device: buildRemoteSessionDevice(name: 'Tablet Tolva'),
    );
  }

  /// Its peers connect and the picture arrives.
  Future<void> connectAssistance(WidgetTester tester) async {
    realtime.answerRelayAck({
      'delivered': true,
      'remoteSessionId': remoteSessionId,
    });
    await settle(tester);
    peers.last
      ..emitPeerState(WebRtcPeerConnectionState.connected)
      ..emitControlChannelState(WebRtcDataChannelState.open)
      ..emitRemoteVideoTrack();
    await settle(tester);
    renderers.last.reportVideoAspectRatio(1200 / 1920);
    await settle(tester);
  }
}
