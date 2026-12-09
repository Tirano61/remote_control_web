import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/features/technician_realtime/data/realtime_contract.dart';
import 'package:remote_control_web/features/technician_realtime/data/technician_realtime_client_impl.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/join_remote_session_result.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/technician_realtime_status.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/realtime_test_doubles.dart';

/// WEB Prompt 28: what the `/technicians` client does when the backend closes
/// the socket on purpose, and with join acknowledgements that arrive after the
/// join was given up on.
void main() {
  const sessionId = '3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10';
  const otherSessionId = '9a0f3d1b-4c88-9e64-6f2a-5c7e8b103d1b';

  late RecordingGatewayFactory factory;
  late TechnicianRealtimeClientImpl client;

  Map<String, Object?> accepted(String id) => {
    'joined': true,
    'remoteSessionId': id,
    'peerJoined': true,
  };

  setUp(() {
    factory = RecordingGatewayFactory();
    client = TechnicianRealtimeClientImpl(
      config: const AppConfig(backendBaseUrl: 'http://localhost:3000'),
      tokenProvider: InMemoryUserTokenProvider('user-jwt'),
      gatewayFactory: factory.call,
      ackTimeout: const Duration(seconds: 5),
    );
  });

  tearDown(() => client.dispose());

  Future<void> connected() async {
    await client.connect();
    factory.last.completeHandshake();
  }

  group('io server disconnect', () {
    test('is reported apart from a lost connection', () async {
      await connected();
      final statuses = <TechnicianRealtimeStatus>[];
      final subscription = client.statusChanges.listen(statuses.add);

      factory.last.closeFromServer();
      await Future<void>.delayed(Duration.zero);

      expect(client.status, isA<TechnicianRealtimeServerDisconnected>());
      expect(client.status.isConnected, isFalse);
      expect(statuses, [const TechnicianRealtimeServerDisconnected()]);
      await subscription.cancel();
    });

    test('the dead socket is released and nothing reconnects on its own',
        () async {
      await connected();
      final gateway = factory.last;

      gateway.closeFromServer();

      expect(gateway.disposeCount, 1);
      expect(factory.gateways, hasLength(1));
    });

    test('a later connect opens a fresh socket, as a new connection', () async {
      await connected();
      factory.last.closeFromServer();

      await client.connect();

      expect(factory.gateways, hasLength(2));
      expect(factory.last.connectCount, 1);
      factory.last.completeHandshake();
      expect(client.status, const TechnicianRealtimeConnected(2));
    });

    test('a revoked token is then refused by the handshake', () async {
      await connected();
      factory.last.closeFromServer();
      await client.connect();

      factory.last.reportConnectError({
        'message': TechnicianRealtimeContract.unauthorizedConnectErrorMessage,
      });

      final status = client.status;
      expect(status, isA<TechnicianRealtimeConnectionError>());
      expect(
        (status as TechnicianRealtimeConnectionError).isAuthenticationError,
        isTrue,
      );
    });

    test('the joined room goes with it', () async {
      await connected();
      final join = client.joinRemoteSession(sessionId);
      factory.last.answerAck(accepted(sessionId));
      await join;
      expect(client.joinedRemoteSessionId, sessionId);

      factory.last.closeFromServer();

      expect(client.joinedRemoteSessionId, isNull);
    });

    test('any other reason is still a reconnection', () async {
      await connected();

      factory.last.dropConnection('ping timeout');

      expect(client.status, isA<TechnicianRealtimeReconnecting>());
      expect(factory.last.disposeCount, 0);
    });
  });

  group('a late join acknowledgement', () {
    test('after the room was forgotten (the assistance ended) changes '
        'nothing', () async {
      await connected();
      final join = client.joinRemoteSession(sessionId);

      client.forgetJoinedRemoteSession();
      factory.last.answerAck(accepted(sessionId));

      expect(
        await join,
        const JoinRemoteSessionFailed(
          JoinRemoteSessionFailureReason.superseded,
        ),
      );
      expect(client.joinedRemoteSessionId, isNull);
    });

    test('after the connection dropped and came back changes nothing',
        () async {
      await connected();
      final gateway = factory.last;
      final join = client.joinRemoteSession(sessionId);

      gateway
        ..dropConnection()
        ..completeHandshake();
      gateway.answerAckAt(0, accepted(sessionId));

      expect(
        await join,
        const JoinRemoteSessionFailed(
          JoinRemoteSessionFailureReason.superseded,
        ),
      );
      expect(client.joinedRemoteSessionId, isNull);
    });

    test('after the server closed the socket changes nothing', () async {
      await connected();
      final gateway = factory.last;
      final join = client.joinRemoteSession(sessionId);

      gateway
        ..closeFromServer()
        ..answerAckAt(0, accepted(sessionId));

      expect(
        await join,
        const JoinRemoteSessionFailed(
          JoinRemoteSessionFailureReason.superseded,
        ),
      );
      expect(client.joinedRemoteSessionId, isNull);
    });

    test('of a previous session never overrides the newer join', () async {
      await connected();
      final gateway = factory.last;
      final oldJoin = client.joinRemoteSession(sessionId);
      final newJoin = client.joinRemoteSession(otherSessionId);

      gateway
        ..answerAckAt(1, accepted(otherSessionId))
        ..answerAckAt(0, accepted(sessionId));

      expect(await newJoin, isA<JoinRemoteSessionAccepted>());
      expect(
        await oldJoin,
        const JoinRemoteSessionFailed(
          JoinRemoteSessionFailureReason.superseded,
        ),
      );
      expect(client.joinedRemoteSessionId, otherSessionId);
    });

    test('a late refusal does not drop the newer membership either', () async {
      await connected();
      final gateway = factory.last;
      final oldJoin = client.joinRemoteSession(sessionId);
      final newJoin = client.joinRemoteSession(otherSessionId);

      gateway
        ..answerAckAt(1, accepted(otherSessionId))
        ..answerAckAt(0, {'joined': false, 'error': 'UNAUTHORIZED'});

      await newJoin;
      await oldJoin;
      expect(client.joinedRemoteSessionId, otherSessionId);
    });

    test('a current one is still applied', () async {
      await connected();
      final join = client.joinRemoteSession(sessionId);

      factory.last.answerAck(accepted(sessionId));

      expect(await join, isA<JoinRemoteSessionAccepted>());
      expect(client.joinedRemoteSessionId, sessionId);
    });
  });
}
