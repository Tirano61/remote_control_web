import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/composition_root.dart';
import 'package:remote_control_web/app/console/technician_console_coordinator.dart';
import 'package:remote_control_web/app/remote_control_app.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/presentation/format/elapsed_label.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_ended_by.dart';
import 'package:remote_control_web/features/remote_session/presentation/bloc/remote_session/remote_session_bloc.dart';
import 'package:remote_control_web/features/remote_session/presentation/widgets/active_assistance_section.dart';
import 'package:remote_control_web/features/signaling/data/technician_signaling_client_impl.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';

import '../../../support/auth_test_doubles.dart';
import '../../../support/console_test_doubles.dart';
import '../../../support/device_administration_test_doubles.dart';
import '../../../support/device_applications_test_doubles.dart';
import '../../../support/ice_configuration_test_doubles.dart';
import '../../../support/realtime_test_doubles.dart';
import '../../../support/history_test_doubles.dart';
import '../../../support/remote_session_test_doubles.dart';
import '../../../support/user_administration_test_doubles.dart';
import '../../../support/webrtc_test_doubles.dart';

/// WEB Prompt 28, as the technician sees it.
void main() {
  late FakeAuthRemoteDataSource auth;
  late InMemoryUserTokenStorage storage;
  late FakeRemoteSessionRepository remoteSessions;
  late FakeTechnicianRealtimeClient realtime;
  late FakeWebRtcPeerClient peers;

  setUp(() {
    auth = FakeAuthRemoteDataSource()..checkStatusResponse = technicianSession;
    storage = InMemoryUserTokenStorage()..token = 'stored-user-jwt';
    remoteSessions = FakeRemoteSessionRepository();
    realtime = FakeTechnicianRealtimeClient();
    peers = FakeWebRtcPeerClient();
  });

  Future<void> settleUi(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  Future<void> pumpWorkingAssistance(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    remoteSessions.current = buildRemoteSession();
    realtime.peerJoinedOnJoin = true;
    await tester.pumpWidget(
      RemoteControlApp(
        dependencies: AppDependencies(
          config: const AppConfig(backendBaseUrl: 'http://localhost:3000'),
          authRepository: AuthRepositoryImpl(
            remoteDataSource: auth,
            tokenStorage: storage,
          ),
          deviceRepository: FakeDeviceRepository(),
          deviceApplicationsRepository: FakeDeviceApplicationsRepository(),
          deviceAdministrationRepository: FakeDeviceAdministrationRepository(),
          userAdministrationRepository: FakeUserAdministrationRepository(),
          supportRequestRepository: FakeSupportRequestRepository(),
          remoteSessionRepository: remoteSessions,
          remoteSessionHistoryRepository: FakeRemoteSessionHistoryRepository(),
          pendingRemoteSessionCloseStore:
              InMemoryPendingRemoteSessionCloseStore(),
          technicianRealtimeClient: realtime,
          technicianSignalingClient: TechnicianSignalingClientImpl(
            transport: realtime,
          ),
          webRtcPeerClient: peers,
          iceConfigurationRepository: FakeIceConfigurationRepository(),
          remoteVideoRendererFactory: FakeRemoteVideoRendererFactory().create,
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
      ..emitControlChannelState(WebRtcDataChannelState.open)
      ..emitPeerState(WebRtcPeerConnectionState.connected)
      ..emitRemoteVideoTrack('screen-0');
    await settleUi(tester);
    expect(find.text('Estado: Asistencia en curso'), findsOneWidget);
  }

  testWidgets('a SYSTEM close says the server ended it, by whom and when', (
    tester,
  ) async {
    await pumpWorkingAssistance(tester);
    remoteSessions.closedElsewhere(RemoteSessionEndedBy.system);

    realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
    await settleUi(tester);

    expect(find.byKey(const Key('active_assistance_section')), findsNothing);
    expect(find.text(kRemoteSessionEndedBySystemNotice), findsOneWidget);
    // Never presented as the technician's own close.
    expect(find.text(kRemoteSessionFinishedNotice), findsNothing);
    final endedAt = DateTime.utc(2026, 3, 11, 9, 38, 5);
    expect(
      find.text(
        'Finalizada por el sistema a las '
        '${timeOfDayWithSeconds(endedAt)}.',
      ),
      findsOneWidget,
    );

    // Dismissed, the console is back to normal.
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('remote_session_finished_notice')),
        matching: find.byType(IconButton),
      ),
    );
    await settleUi(tester);
    expect(find.text(kRemoteSessionEndedBySystemNotice), findsNothing);
    expect(find.byKey(const Key('remote_session_ended_details')), findsNothing);
  });

  testWidgets('the server closing the socket pauses control while the '
      'session is verified', (tester) async {
    await pumpWorkingAssistance(tester);
    final gate = Completer<void>();
    auth.checkStatusGate = gate.future;

    realtime.emitServerDisconnected();
    await settleUi(tester);

    expect(find.text(kControlPausedServerClosedNotice), findsOneWidget);
    gate.complete();
    await settleUi(tester);
  });

  testWidgets('a revoked technician goes back to the login page, told why', (
    tester,
  ) async {
    await pumpWorkingAssistance(tester);
    remoteSessions
      ..closedElsewhere(RemoteSessionEndedBy.system)
      ..currentFailure = const AuthFailure();
    auth.checkStatusError = unauthorized;

    realtime.emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM');
    realtime.emitServerDisconnected();
    await settleUi(tester);

    expect(find.text('Estado: Asistencia en curso'), findsNothing);
    expect(
      find.textContaining(kSignedOutAssistanceEndedBySystemNotice),
      findsOneWidget,
    );
    expect(find.text('FINALIZAR ASISTENCIA'), findsNothing);
    expect(storage.token, isNull);
    expect(peers.last.isClosed, isTrue);
  });
}
