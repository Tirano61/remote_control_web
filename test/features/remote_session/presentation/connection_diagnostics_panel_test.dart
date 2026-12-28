import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/composition_root.dart';
import 'package:remote_control_web/app/remote_control_app.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/remote_session/presentation/format/transport_labels.dart';
import 'package:remote_control_web/features/remote_session/presentation/widgets/active_assistance_section.dart';
import 'package:remote_control_web/features/remote_session/presentation/widgets/connection_diagnostics_panel.dart';
import 'package:remote_control_web/features/signaling/data/technician_signaling_client_impl.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/ice_configuration_answer.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_transport_sample.dart';
import 'package:remote_control_web/features/webrtc/presentation/bloc/webrtc_transport/webrtc_transport_cubit.dart';

import '../../../support/auth_test_doubles.dart';
import '../../../support/console_test_doubles.dart';
import '../../../support/device_administration_test_doubles.dart';
import '../../../support/device_applications_test_doubles.dart';
import '../../../support/history_test_doubles.dart';
import '../../../support/ice_configuration_test_doubles.dart';
import '../../../support/realtime_test_doubles.dart';
import '../../../support/remote_session_test_doubles.dart';
import '../../../support/user_administration_test_doubles.dart';
import '../../../support/webrtc_test_doubles.dart';

/// What the technician reads about the connection, in the real console.
void main() {
  late FakeRemoteSessionRepository remoteSessions;
  late FakeTechnicianRealtimeClient realtime;
  late FakeWebRtcPeerClient peers;
  late FakeIceConfigurationRepository ice;
  late FakeRemoteVideoRendererFactory renderers;

  setUp(() {
    remoteSessions = FakeRemoteSessionRepository()
      ..current = buildRemoteSession(
        status: RemoteSessionStatus.active,
        connectedAt: DateTime.utc(2026, 3, 11, 9, 35, 12),
      );
    realtime = FakeTechnicianRealtimeClient()..peerJoinedOnJoin = true;
    peers = FakeWebRtcPeerClient();
    ice = FakeIceConfigurationRepository();
    renderers = FakeRemoteVideoRendererFactory();
  });

  Future<void> settleUi(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  Future<void> pumpConsole(
    WidgetTester tester, {
    Size viewSize = const Size(1400, 1400),
  }) async {
    tester.view.physicalSize = viewSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      RemoteControlApp(
        dependencies: AppDependencies(
          config: const AppConfig(backendBaseUrl: 'http://localhost:3000'),
          authRepository: AuthRepositoryImpl(
            remoteDataSource: FakeAuthRemoteDataSource()
              ..checkStatusResponse = technicianSession,
            tokenStorage: InMemoryUserTokenStorage()..token = 'stored-user-jwt',
          ),
          deviceRepository: FakeDeviceRepository()..devices = [buildDevice()],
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
          iceConfigurationRepository: ice,
          remoteVideoRendererFactory: renderers.create,
        ),
      ),
    );
    await settleUi(tester);
    realtime.emitConnected();
    await settleUi(tester);
  }

  Future<void> connect(WidgetTester tester) async {
    realtime.answerRelayAck({
      'delivered': true,
      'remoteSessionId': remoteSessionId,
    });
    await settleUi(tester);
    peers.last
      ..emitPeerState(WebRtcPeerConnectionState.connected)
      ..emitControlChannelState(WebRtcDataChannelState.open);
    await settleUi(tester);
  }

  WebRtcTransportSample sample({
    WebRtcTransportRoute route = WebRtcTransportRoute.relay,
    WebRtcTransportProtocol? protocol = WebRtcTransportProtocol.tcp,
    int second = 0,
    int? bytes,
  }) => WebRtcTransportSample(
    pairId: 'CP1',
    route: route,
    protocol: protocol,
    roundTripTime: const Duration(microseconds: 41600),
    bytesReceived: bytes,
    packetsReceived: 976,
    packetsLost: 24,
    takenAt: Duration(seconds: second),
  );

  Future<void> toggle(WidgetTester tester) async {
    final button = find.byKey(const Key('connection_diagnostics_toggle'));
    await tester.ensureVisible(button);
    await settleUi(tester);
    await tester.tap(button);
    await settleUi(tester);
  }

  String? fact(WidgetTester tester, String id) {
    final finder = find.byKey(
      Key('connection_diagnostics_$id'),
      skipOffstage: false,
    );
    if (finder.evaluate().isEmpty) return null;
    return tester.widget<Text>(finder).textSpan!.toPlainText();
  }

  String? statusLine(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('webrtc_status'))).data;

  Future<void> nextSample(
    WidgetTester tester,
    WebRtcTransportSample? next,
  ) async {
    peers.last.transportSample = next;
    await tester.pump(WebRtcTransportCubit.defaultInterval);
    await settleUi(tester);
  }

  testWidgets('closed until it is opened, and nobody is asked meanwhile', (
    tester,
  ) async {
    await pumpConsole(tester);
    await connect(tester);

    expect(find.text('Conexión WebRTC'), findsOneWidget);
    expect(find.byKey(const Key('connection_diagnostics')), findsNothing);
    await tester.pump(const Duration(seconds: 30));
    expect(peers.last.sampleTransportCount, 0);

    await toggle(tester);
    expect(find.byKey(const Key('connection_diagnostics')), findsOneWidget);
    expect(peers.last.sampleTransportCount, 1);

    await toggle(tester);
    final asked = peers.last.sampleTransportCount;
    await tester.pump(const Duration(seconds: 30));
    expect(find.byKey(const Key('connection_diagnostics')), findsNothing);
    expect(peers.last.sampleTransportCount, asked);
  });

  testWidgets('a relayed connection, with everything the browser gives', (
    tester,
  ) async {
    await pumpConsole(tester);
    await connect(tester);
    peers.last.transportSample = sample(bytes: 1000000);
    await toggle(tester);
    await nextSample(tester, sample(second: 2, bytes: 2475000));

    expect(fact(tester, 'state'), 'Estado: Conectado');
    expect(fact(tester, 'route'), 'Transporte: TURN');
    expect(fact(tester, 'protocol'), 'Protocolo: TCP');
    expect(fact(tester, 'rtt'), 'RTT: 42 ms');
    expect(fact(tester, 'bitrate'), 'Bitrate recibido: 5,9 Mbit/s');
    expect(fact(tester, 'loss'), 'Paquetes perdidos: 2,4 %');
    expect(fact(tester, 'signaling'), 'Señalización: Conectada');
  });

  testWidgets('a direct one, and only what is known of it', (tester) async {
    await pumpConsole(tester);
    await connect(tester);
    peers.last.transportSample = const WebRtcTransportSample(
      pairId: 'CP1',
      route: WebRtcTransportRoute.direct,
      takenAt: Duration.zero,
    );
    await toggle(tester);

    expect(fact(tester, 'route'), 'Transporte: Directo');
    for (final unknown in ['protocol', 'rtt', 'bitrate', 'loss']) {
      expect(fact(tester, unknown), isNull);
    }
  });

  testWidgets('a route that cannot be told from a relay of the tablet: not '
      'claimed, and the rest is shown', (tester) async {
    await pumpConsole(tester);
    await connect(tester);
    peers.last.transportSample = const WebRtcTransportSample(
      pairId: 'CP1',
      protocol: WebRtcTransportProtocol.udp,
      roundTripTime: Duration(milliseconds: 50),
      takenAt: Duration.zero,
    );
    await toggle(tester);

    expect(fact(tester, 'state'), 'Estado: Conectado');
    expect(fact(tester, 'route'), 'Transporte: $kTransportUnavailableLabel');
    expect(fact(tester, 'protocol'), 'Protocolo: UDP');
    expect(fact(tester, 'rtt'), 'RTT: 50 ms');
  });

  testWidgets('a browser that does not say it: told so, and not guessed from '
      'the servers', (tester) async {
    ice.onRequest = (id, request) =>
        IceConfigurationIssued(issuedTurn(id, request));
    await pumpConsole(tester);
    await connect(tester);
    await toggle(tester);

    expect(fact(tester, 'state'), 'Estado: Conectado');
    expect(fact(tester, 'route'), 'Transporte: $kTransportUnavailableLabel');
    expect(find.textContaining('TURN'), findsNothing);
  });

  testWidgets('a transport that works proves neither picture nor control', (
    tester,
  ) async {
    // Connected, and the backend not told yet: the session is CONNECTING.
    remoteSessions
      ..current = buildRemoteSession()
      ..activateFailure = const NetworkFailure();
    await pumpConsole(tester);
    await connect(tester);
    peers.last.transportSample = sample();
    await toggle(tester);

    expect(fact(tester, 'state'), 'Estado: Conectado');
    expect(fact(tester, 'video'), 'Video: Sin video');
    expect(fact(tester, 'control'), 'Control remoto: No habilitado');

    remoteSessions.current = buildRemoteSession(
      status: RemoteSessionStatus.active,
      connectedAt: DateTime.utc(2026, 3, 11, 9, 35, 12),
    );
    realtime.emitRemoteSessionActive(remoteSessionId);
    peers.last.emitRemoteVideoTrack();
    await settleUi(tester);
    expect(fact(tester, 'video'), 'Video: Esperando la primera imagen');
    expect(fact(tester, 'control'), 'Control remoto: Habilitado');

    renderers.last.reportVideoAspectRatio(1200 / 1920);
    await settleUi(tester);
    expect(fact(tester, 'video'), 'Video: Con imagen');
  });

  testWidgets('without the socket the transport goes on, the signaling and the '
      'control do not', (tester) async {
    await pumpConsole(tester);
    await connect(tester);
    peers.last.transportSample = sample();
    await toggle(tester);
    expect(fact(tester, 'control'), 'Control remoto: Habilitado');

    realtime.emitReconnecting();
    await settleUi(tester);

    expect(fact(tester, 'state'), 'Estado: Conectado');
    expect(fact(tester, 'route'), 'Transporte: TURN');
    expect(fact(tester, 'signaling'), 'Señalización: Sin conexión');
    expect(fact(tester, 'control'), 'Control remoto: No habilitado');
  });

  testWidgets('HISTORIAL in front: not asked; back on the PANEL: asked again, '
      'of the same connection', (tester) async {
    await pumpConsole(tester);
    await connect(tester);
    peers.last.transportSample = sample();
    await toggle(tester);

    await tester.tap(find.byKey(const Key('console_nav_history')));
    await settleUi(tester);
    final asked = peers.last.sampleTransportCount;
    await tester.pump(const Duration(seconds: 30));
    expect(peers.last.sampleTransportCount, asked);

    await tester.tap(find.byKey(const Key('console_nav_panel')));
    await settleUi(tester);
    expect(peers.last.sampleTransportCount, asked + 1);
    expect(fact(tester, 'route'), 'Transporte: TURN');
    expect(peers.sessions, hasLength(1));
    expect(peers.last.isClosed, isFalse);
  });

  testWidgets('the browser tab hidden: not asked', (tester) async {
    await pumpConsole(tester);
    await connect(tester);
    await toggle(tester);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );

    // Another window has the focus: this one is still in view.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    final before = peers.last.sampleTransportCount;
    await nextSample(tester, sample());
    expect(peers.last.sampleTransportCount, greaterThan(before));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    final hidden = peers.last.sampleTransportCount;
    await tester.pump(const Duration(seconds: 30));
    expect(peers.last.sampleTransportCount, hidden);
  });

  testWidgets('lost, recovering, and another connection: nothing of the old '
      'one stays', (tester) async {
    await pumpConsole(tester);
    await connect(tester);
    peers.last.transportSample = sample();
    await toggle(tester);

    peers.last.emitPeerState(WebRtcPeerConnectionState.disconnected);
    await settleUi(tester);
    expect(fact(tester, 'state'), 'Estado: Recuperando');
    expect(fact(tester, 'route'), 'Transporte: $kTransportUnavailableLabel');
    expect(fact(tester, 'rtt'), isNull);

    final lost = peers.last;
    lost.emitPeerState(WebRtcPeerConnectionState.failed);
    await settleUi(tester);
    expect(peers.last, isNot(same(lost)));
    expect(fact(tester, 'state'), 'Estado: Recuperando');

    await connect(tester);
    await nextSample(
      tester,
      sample(
        route: WebRtcTransportRoute.direct,
        protocol: WebRtcTransportProtocol.udp,
      ),
    );
    expect(fact(tester, 'state'), 'Estado: Conectado');
    expect(fact(tester, 'route'), 'Transporte: Directo');
  });

  testWidgets('FINALIZAR with it open: it goes, and nothing is asked any '
      'more', (tester) async {
    await pumpConsole(tester);
    await connect(tester);
    await toggle(tester);
    await tester.tap(find.byKey(const Key('close_remote_session_button')));
    await settleUi(tester);

    final asked = peers.last.sampleTransportCount;
    expect(find.text('Conexión WebRTC'), findsNothing);
    await tester.pump(const Duration(seconds: 30));
    expect(peers.last.sampleTransportCount, asked);
    expect(peers.last.isClosed, isTrue);
  });

  testWidgets('a narrow window: nothing overflows', (tester) async {
    await pumpConsole(tester, viewSize: const Size(360, 800));
    await connect(tester);
    peers.last.transportSample = sample();
    await toggle(tester);
    expect(tester.takeException(), isNull);
    expect(fact(tester, 'route'), 'Transporte: TURN');
  });

  group('the configuration', () {
    testWidgets('being asked for, and then the connection', (tester) async {
      ice.isHolding = true;
      await pumpConsole(tester);
      expect(statusLine(tester), kWebRtcConfiguringNotice);
      await toggle(tester);
      expect(fact(tester, 'state'), 'Estado: Conectando');

      ice.release();
      await settleUi(tester);
      expect(statusLine(tester), 'Conectando con el dispositivo...');
      await connect(tester);
      expect(statusLine(tester), 'Conexión remota establecida');
      expect(fact(tester, 'state'), 'Estado: Conectado');
    });

    testWidgets('not obtained: said as it is, retried, and then REINTENTAR', (
      tester,
    ) async {
      ice.onRequest = (_, _) => const IceConfigurationUnavailable();
      await pumpConsole(tester);
      expect(statusLine(tester), kWebRtcConfigurationRetryNotice);
      expect(find.text('REINTENTAR CONEXIÓN'), findsOneWidget);

      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(seconds: 16));
      await tester.pump(const Duration(seconds: 31));
      await settleUi(tester);
      expect(statusLine(tester), kWebRtcConfigurationFailedNotice);
      await toggle(tester);
      expect(
        fact(tester, 'state'),
        'Estado: Error. $kWebRtcConfigurationFailedNotice',
      );

      ice.onRequest = (id, request) =>
          IceConfigurationIssued(issuedTurn(id, request));
      await tester.tap(find.byKey(const Key('webrtc_retry_button')));
      await settleUi(tester);
      expect(peers.sessions, hasLength(1));
      await connect(tester);
      expect(statusLine(tester), 'Conexión remota establecida');
    });

    testWidgets('refused: no retry is promised, and no code is shown', (
      tester,
    ) async {
      ice.onRequest = (_, _) =>
          const IceConfigurationRefused(IceConfigurationRefusal.notFound);
      await pumpConsole(tester);
      expect(statusLine(tester), kWebRtcConfigurationFailedNotice);
      expect(find.textContaining('404'), findsNothing);
      expect(find.textContaining('notFound'), findsNothing);
      expect(find.text('REINTENTAR CONEXIÓN'), findsOneWidget);
      expect(
        find.byKey(const Key('close_remote_session_button')),
        findsOneWidget,
      );
    });

    testWidgets('no credential and no server is ever on screen', (
      tester,
    ) async {
      ice.onRequest = (id, request) =>
          IceConfigurationIssued(issuedTurn(id, request));
      await pumpConsole(tester);
      await connect(tester);
      peers.last.transportSample = sample();
      await toggle(tester);
      final shown = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((text) => text.text.toPlainText())
          .join('\n');
      expect(shown, contains('Transporte: TURN'));
      for (final secret in ['credential-secret', 'username-secret', turnHost]) {
        expect(shown, isNot(contains(secret)));
      }
    });
  });

  testWidgets('a connection that could not be established is an error of the '
      'transport', (tester) async {
    await pumpConsole(tester);
    await toggle(tester);
    for (var attempt = 0; attempt < 5; attempt++) {
      peers.last.emitPeerState(WebRtcPeerConnectionState.failed);
      await settleUi(tester);
      await tester.pump(const Duration(seconds: 31));
      await settleUi(tester);
    }
    expect(
      fact(tester, 'state'),
      'Estado: Error. $kWebRtcTransportFailedNotice',
    );
    expect(statusLine(tester), kWebRtcFailedNotice);
  });

  test('the labels', () {
    expect(roundTripTimeLabel(const Duration(microseconds: 400)), '< 1 ms');
    expect(roundTripTimeLabel(const Duration(milliseconds: 180)), '180 ms');
    expect(bitrateLabel(0), '0 kbit/s');
    expect(bitrateLabel(38400), '38 kbit/s');
    expect(bitrateLabel(5900000), '5,9 Mbit/s');
    expect(packetLossLabel(0), '0 %');
    expect(packetLossLabel(0.0004), '< 0,1 %');
    expect(packetLossLabel(0.024), '2,4 %');
  });
}
