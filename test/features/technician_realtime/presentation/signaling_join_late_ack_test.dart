import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/features/technician_realtime/data/technician_realtime_client_impl.dart';
import 'package:remote_control_web/features/technician_realtime/presentation/bloc/signaling_join/signaling_join_bloc.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/realtime_test_doubles.dart';

Future<void> settle() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// WEB Prompt 28: the acknowledgement of a join that was given up on — the
/// session ended, the room was reset, the same join was asked for again —
/// never makes the console believe it is in a room.
void main() {
  const sessionId = '3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10';
  const nextSessionId = '9a0f3d1b-4c88-9e64-6f2a-5c7e8b103d1b';

  late RecordingGatewayFactory factory;
  late TechnicianRealtimeClientImpl client;
  late SignalingJoinBloc bloc;

  Map<String, Object?> accepted(String id) => {
    'joined': true,
    'remoteSessionId': id,
    'peerJoined': true,
  };

  setUp(() async {
    factory = RecordingGatewayFactory();
    client = TechnicianRealtimeClientImpl(
      config: const AppConfig(backendBaseUrl: 'http://localhost:3000'),
      tokenProvider: InMemoryUserTokenProvider('user-jwt'),
      gatewayFactory: factory.call,
      ackTimeout: const Duration(seconds: 5),
    );
    bloc = SignalingJoinBloc(client: client);
    await client.connect();
    factory.last.completeHandshake();
  });

  tearDown(() async {
    await bloc.close();
    await client.dispose();
  });

  test('the session ended while the ACK travelled: nothing is joined', () async {
    bloc.add(
      const SignalingJoinRequested(remoteSessionId: sessionId, connectionId: 1),
    );
    await settle();
    expect(bloc.state, const SignalingJoining(sessionId));

    // remote-session:closed -> the console resets the room.
    bloc.add(const SignalingJoinReset());
    await settle();
    factory.last.answerAck(accepted(sessionId));
    await settle();

    expect(bloc.state, const SignalingIdle());
    expect(client.joinedRemoteSessionId, isNull);
  });

  test('the old ACK of a join asked for again does not answer the new one',
      () async {
    bloc.add(
      const SignalingJoinRequested(remoteSessionId: sessionId, connectionId: 1),
    );
    await settle();
    // NOT_JOINED -> reset + forced rejoin of the very same (session, socket).
    bloc
      ..add(const SignalingJoinReset())
      ..add(
        const SignalingJoinRequested(
          remoteSessionId: sessionId,
          connectionId: 1,
          force: true,
        ),
      );
    await settle();

    factory.last.answerAckAt(0, accepted(sessionId));
    await settle();
    // Still waiting for its own answer, not turned into a failure either.
    expect(bloc.state, const SignalingJoining(sessionId));

    factory.last.answerAckAt(1, accepted(sessionId));
    await settle();
    expect(bloc.state, isA<SignalingJoined>());
    expect(client.joinedRemoteSessionId, sessionId);
  });

  test('the ACK of the previous assistance never interferes with the next',
      () async {
    bloc.add(
      const SignalingJoinRequested(remoteSessionId: sessionId, connectionId: 1),
    );
    await settle();
    bloc
      ..add(const SignalingJoinReset())
      ..add(
        const SignalingJoinRequested(
          remoteSessionId: nextSessionId,
          connectionId: 1,
        ),
      );
    await settle();

    factory.last
      ..answerAckAt(1, accepted(nextSessionId))
      ..answerAckAt(0, accepted(sessionId));
    await settle();

    expect(bloc.state, const SignalingJoined(nextSessionId, peerJoined: true));
    expect(client.joinedRemoteSessionId, nextSessionId);
  });
}
