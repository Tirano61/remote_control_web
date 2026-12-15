import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_connection_state.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_transport_sample.dart';
import 'package:remote_control_web/features/webrtc/presentation/bloc/webrtc_session/webrtc_session_bloc.dart';
import 'package:remote_control_web/features/webrtc/presentation/bloc/webrtc_transport/webrtc_transport_cubit.dart';

import '../../../support/ice_configuration_test_doubles.dart';
import '../../../support/webrtc_test_doubles.dart';

const _session = '3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10';
const _otherSession = '9a0f3d1b-4c88-9e64-6f2a-5c7e8b103d1b';
const _interval = WebRtcTransportCubit.defaultInterval;

WebRtcTransportSample _sample({
  int at = 0,
  String pairId = 'CP1',
  WebRtcTransportRoute route = WebRtcTransportRoute.direct,
  WebRtcTransportProtocol? protocol = WebRtcTransportProtocol.udp,
  Duration? roundTripTime = const Duration(milliseconds: 5),
  int? bytes,
  int? received,
  int? lost,
}) => WebRtcTransportSample(
  pairId: pairId,
  route: route,
  protocol: protocol,
  roundTripTime: roundTripTime,
  bytesReceived: bytes,
  packetsReceived: received,
  packetsLost: lost,
  takenAt: Duration(seconds: at),
);

class _Harness {
  _Harness(this.time) {
    bloc = WebRtcSessionBloc(
      peerClient: peers,
      signalingClient: signaling,
      iceConfigurations: FakeIceConfigurationSource(),
    );
    cubit = WebRtcTransportCubit(
      remoteSessionId: _session,
      webRtcSessionBloc: bloc,
    );
    cubit.stream.listen(states.add);
  }

  final FakeAsync time;
  final peers = FakeWebRtcPeerClient();
  final signaling = FakeTechnicianSignalingClient()
    ..joinedRemoteSessionId = _session;
  late final WebRtcSessionBloc bloc;
  late final WebRtcTransportCubit cubit;
  final List<WebRtcTransportState> states = [];

  FakeWebRtcPeerSession get peer => peers.last;
  WebRtcTransportState get state => cubit.state;

  void run() {
    for (var i = 0; i < 12; i++) {
      time.elapse(Duration.zero);
    }
  }

  void connect({
    String id = _session,
    bool isRecovery = false,
    WebRtcTransportSample? sample,
  }) {
    bloc.add(WebRtcNegotiationRequested(id, isRecovery: isRecovery));
    run();
    signaling.emitAnswer(id);
    peer
      ..transportSample = sample
      ..emitPeerState(WebRtcPeerConnectionState.connected)
      ..emitControlChannelState(WebRtcDataChannelState.open);
    run();
  }

  void show() {
    cubit.watch(isVisible: true);
    run();
  }

  void hide() {
    cubit.watch(isVisible: false);
    run();
  }

  /// The next sample is due, and is this.
  void next(WebRtcTransportSample? sample) {
    peer.transportSample = sample;
    time.elapse(_interval);
    run();
  }
}

void main() {
  final log = <String>[];
  setUpAll(
    () =>
        debugPrint = (String? message, {int? wrapWidth}) =>
            log.add(message ?? ''),
  );
  tearDownAll(() => debugPrint = debugPrintThrottled);
  setUp(log.clear);

  void onClock(void Function(_Harness h) body) => fakeAsync((time) {
    final h = _Harness(time);
    body(h);
    unawaited(h.cubit.close());
    h.bloc.add(const WebRtcSessionTerminated());
    h.run();
    unawaited(h.bloc.close());
    h.run();
    expect(time.pendingTimers, isEmpty, reason: 'a timer was left');
  });

  group('when the browser is asked', () {
    test('never while nobody looks', () {
      onClock((h) {
        h.connect();
        h.time.elapse(const Duration(minutes: 10));
        expect(h.peer.sampleTransportCount, 0);
        expect(h.cubit.isSampling, isFalse);
        expect(h.state, WebRtcTransportState.unavailable);
      });
    });

    test('never while there is no connection', () {
      onClock((h) {
        h.show();
        h.bloc.add(const WebRtcNegotiationRequested(_session));
        h.run();
        h.time.elapse(const Duration(seconds: 15));
        expect(h.peer.sampleTransportCount, 0);
      });
    });

    test('at once, and then at its interval', () {
      onClock((h) {
        h.connect();
        h.peer.transportSample = _sample();
        h.show();
        expect(h.peer.sampleTransportCount, 1);
        expect(h.state.route, WebRtcTransportRoute.direct);
        h.time.elapse(_interval * 3);
        expect(h.peer.sampleTransportCount, 4);
      });
    });

    test('one question at a time, however long the browser takes', () {
      onClock((h) {
        h.connect();
        final gate = Completer<void>();
        h.peer.sampleTransportGate = gate.future;
        h.show();
        h.time.elapse(_interval * 10);
        expect(h.peer.sampleTransportCount, 1);
        gate.complete();
        h.run();
        h.time.elapse(_interval);
        expect(h.peer.sampleTransportCount, 2);
      });
    });

    test('not any more once hidden, and what it said goes', () {
      onClock((h) {
        h.connect();
        h.peer.transportSample = _sample();
        h.show();
        h.hide();
        expect(h.state, WebRtcTransportState.unavailable);
        h.time.elapse(const Duration(minutes: 10));
        expect(h.peer.sampleTransportCount, 1);

        h.show();
        expect(h.peer.sampleTransportCount, 2);
      });
    });

    test('not about another session', () {
      onClock((h) {
        h.signaling.joinedRemoteSessionId = _otherSession;
        h
          ..show()
          ..connect(id: _otherSession);
        expect(h.bloc.state.isConnected, isTrue);
        h.time.elapse(const Duration(minutes: 1));
        expect(h.peer.sampleTransportCount, 0);
      });
    });

    test('an answer that comes after it was closed is dropped', () {
      onClock((h) {
        h.connect();
        final gate = Completer<void>();
        h.peer
          ..transportSample = _sample()
          ..sampleTransportGate = gate.future;
        h.show();
        unawaited(h.cubit.close());
        h.run();
        gate.complete();
        h.run();
        expect(h.states, isEmpty);
      });
    });
  });

  group('what it says', () {
    test('the selected route, over what, and its round trip', () {
      onClock((h) {
        h
          ..connect()
          ..show()
          ..next(
            _sample(
              route: WebRtcTransportRoute.relay,
              protocol: WebRtcTransportProtocol.tcp,
            ),
          );
        expect(h.state.isAvailable, isTrue);
        expect(h.state.route, WebRtcTransportRoute.relay);
        expect(h.state.protocol, WebRtcTransportProtocol.tcp);
        expect(h.state.roundTripTime, const Duration(milliseconds: 5));
      });
    });

    test('nothing, when the browser does not say', () {
      onClock((h) {
        h
          ..connect()
          ..show()
          ..next(_sample())
          ..next(null);
        expect(h.state, WebRtcTransportState.unavailable);
        expect(h.state.isAvailable, isFalse);
        // And it goes on asking: it may say it later.
        h.next(_sample());
        expect(h.state.isAvailable, isTrue);
      });
    });

    test('the bitrate needs two samples of the same pair', () {
      onClock((h) {
        h
          ..connect()
          ..show()
          ..next(_sample(at: 10, bytes: 100000));
        expect(h.state.bitsPerSecond, isNull);

        h.next(_sample(at: 12, bytes: 350000));
        // 250 000 bytes in 2 s.
        expect(h.state.bitsPerSecond, 1000000);

        // ICE moved to another pair: its count has nothing to do with it.
        h.next(_sample(at: 14, pairId: 'CP2', bytes: 400000));
        expect(h.state.bitsPerSecond, isNull);
        h.next(_sample(at: 16, pairId: 'CP2', bytes: 400000));
        expect(h.state.bitsPerSecond, 0);
      });
    });

    test('a bitrate that makes no sense is not said', () {
      onClock((h) {
        h
          ..connect()
          ..show()
          ..next(_sample(at: 10, bytes: 5000))
          ..next(_sample(at: 12, bytes: 10));
        expect(h.state.bitsPerSecond, isNull);
        h.next(_sample(at: 12, bytes: 5000));
        expect(h.state.bitsPerSecond, isNull);
        h.next(_sample(at: 14));
        expect(h.state.bitsPerSecond, isNull);
      });
    });

    test('the loss, of all there should have been', () {
      onClock((h) {
        h
          ..connect()
          ..show()
          ..next(_sample(received: 990, lost: 10));
        expect(h.state.packetLoss, closeTo(0.01, 1e-9));
        // Duplicates can leave the count below zero.
        h.next(_sample(received: 1000, lost: -3));
        expect(h.state.packetLoss, 0);
        h.next(_sample(received: 0, lost: 0));
        expect(h.state.packetLoss, isNull);
        h.next(_sample(received: 10));
        expect(h.state.packetLoss, isNull);
      });
    });
  });

  group('a connection that changes', () {
    test('lost: nothing is said, and nobody is asked', () {
      onClock((h) {
        h
          ..connect()
          ..show()
          ..next(_sample());
        final asked = h.peer.sampleTransportCount;
        h.peer.emitPeerState(WebRtcPeerConnectionState.disconnected);
        h.run();
        expect(h.state, WebRtcTransportState.unavailable);
        h.time.elapse(const Duration(minutes: 1));
        expect(h.peer.sampleTransportCount, asked);
      });
    });

    test('another peer connection starts from nothing', () {
      onClock((h) {
        h
          ..connect()
          ..show()
          ..next(_sample(at: 10, bytes: 900000));
        final old = h.peer;
        old.emitPeerState(WebRtcPeerConnectionState.failed);
        h
          ..run()
          ..connect(
            isRecovery: true,
            sample: _sample(
              at: 30,
              bytes: 1000000,
              route: WebRtcTransportRoute.relay,
            ),
          );
        expect(h.peer, isNot(same(old)));
        final askedOld = old.sampleTransportCount;
        expect(h.state.route, WebRtcTransportRoute.relay);
        // Same pair name and a bigger count, and still not comparable.
        expect(h.state.bitsPerSecond, isNull);

        h.next(_sample(at: 32, bytes: 1250000));
        expect(h.state.bitsPerSecond, 1000000);
        expect(old.sampleTransportCount, askedOld);
      });
    });

    test('an answer of the replaced one is dropped', () {
      onClock((h) {
        h
          ..connect()
          ..show();
        final old = h.peer;
        final gate = Completer<void>();
        old
          ..transportSample = _sample(route: WebRtcTransportRoute.relay)
          ..sampleTransportGate = gate.future;
        h.time.elapse(_interval);
        old.emitPeerState(WebRtcPeerConnectionState.failed);
        h
          ..run()
          ..connect(isRecovery: true);
        h.next(_sample());

        gate.complete();
        h.run();
        expect(h.state.route, WebRtcTransportRoute.direct);
        expect(
          h.states.map((state) => state.route),
          isNot(contains(WebRtcTransportRoute.relay)),
        );
      });
    });

    test('the assistance over: nothing is left running', () {
      onClock((h) {
        h
          ..connect()
          ..show()
          ..next(_sample());
        h.bloc.add(const WebRtcSessionTerminated());
        h.run();
        expect(h.cubit.isSampling, isFalse);
        expect(h.state, WebRtcTransportState.unavailable);
        expect(h.time.pendingTimers, isEmpty);
      });
    });
  });

  test('it changes nothing of the session, control included', () {
    onClock((h) {
      h
        ..connect()
        ..show();
      final before = h.bloc.state;
      expect(before.canSendRemoteNavigation, isFalse);
      h
        ..next(_sample(at: 1, route: WebRtcTransportRoute.relay))
        ..next(null);
      expect(h.bloc.state, same(before));
    });
  });

  test('the log says the route once, and nothing else', () {
    onClock((h) {
      h
        ..connect()
        ..show()
        ..next(_sample(at: 2))
        ..next(_sample(at: 4))
        ..next(_sample(at: 6, route: WebRtcTransportRoute.relay));
      final lines = log.where((line) => line.contains('webrtc transport'));
      expect(lines.map((line) => line.split('transport ').last), [
        'not available $_session',
        'direct/udp $_session',
        'relay/udp $_session',
      ]);
    });
  });
}
