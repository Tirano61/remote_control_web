import 'dart:async';

import 'package:remote_control_web/features/webrtc/domain/entities/ice_configuration_answer.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/issued_ice_configuration.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_ice_configuration.dart';
import 'package:remote_control_web/features/webrtc/domain/repositories/ice_configuration_repository.dart';
import 'package:remote_control_web/features/webrtc/domain/services/ice_configuration_source.dart';

/// Fictitious. Looked for by the tests that check nothing prints them.
const String turnHost = 'turn.example.net';

/// Configuration [n] the backend issued: every one has its own credentials, so
/// a test can tell which one a peer connection was built with.
WebRtcIceConfiguration turnConfiguration(int n) => WebRtcIceConfiguration(
  iceServers: [
    const WebRtcIceServer(['stun:$turnHost:3478']),
    WebRtcIceServer(
      const [
        'turn:$turnHost:3478?transport=udp',
        'turn:$turnHost:3478?transport=tcp',
      ],
      credentials: WebRtcIceCredentials(
        username: 'username-secret-$n',
        credential: 'credential-secret-$n',
      ),
    ),
  ],
);

IssuedIceConfiguration issuedTurn(
  String remoteSessionId,
  int n, {
  Duration ttl = const Duration(hours: 1),
}) => IssuedIceConfiguration(
  remoteSessionId: remoteSessionId,
  configuration: turnConfiguration(n),
  validity: IceCredentialValidity(
    ttl: ttl,
    expiresAt: DateTime.utc(2026, 12, 15, 15),
  ),
);

IssuedIceConfiguration issuedNothing(String remoteSessionId) =>
    IssuedIceConfiguration(
      remoteSessionId: remoteSessionId,
      configuration: const WebRtcIceConfiguration(),
    );

/// The port the WebRTC BLoC asks. A backend with nothing configured unless the
/// test says otherwise.
class FakeIceConfigurationSource implements IceConfigurationSource {
  IceConfigurationOutcome outcome = const IceConfigurationReady(
    WebRtcIceConfiguration(),
  );

  /// Keeps every answer back until [answer].
  bool isHolding = false;

  final List<String> asked = [];
  int abandonCount = 0;
  int forgetCount = 0;

  final List<Completer<IceConfigurationOutcome>> _held = [];

  int get heldCount => _held.length;

  @override
  Future<IceConfigurationOutcome> obtain(String remoteSessionId) {
    asked.add(remoteSessionId);
    if (!isHolding) return Future.value(outcome);
    final completer = Completer<IceConfigurationOutcome>();
    _held.add(completer);
    return completer.future;
  }

  /// The answer to the [index]-th request held, however late.
  void answer(IceConfigurationOutcome outcome, {int? index}) =>
      _held[index ?? _held.length - 1].complete(outcome);

  @override
  void abandon() => abandonCount++;

  @override
  void forget() => forgetCount++;
}

/// The backend behind the real `RemoteSessionIceConfigurations`.
class FakeIceConfigurationRepository implements IceConfigurationRepository {
  /// What it answers, given the session and how many requests there were. By
  /// default, a backend with nothing configured.
  IceConfigurationAnswer Function(String remoteSessionId, int request)
  onRequest = (id, _) => IceConfigurationIssued(issuedNothing(id));

  /// Keeps every answer back until [release].
  bool isHolding = false;

  /// The session of every request, in order.
  final List<String> requests = [];

  /// How many were given up on while nobody had answered them.
  int cancelledCount = 0;

  int _inFlight = 0;
  int maxInFlight = 0;

  final List<Completer<void>> _gates = [];

  int get inFlight => _inFlight;

  @override
  Future<IceConfigurationAnswer> request(
    String remoteSessionId, {
    required Future<void> abandoned,
  }) async {
    requests.add(remoteSessionId);
    final number = requests.length;
    _inFlight++;
    if (_inFlight > maxInFlight) maxInFlight = _inFlight;
    try {
      if (isHolding) {
        final gate = Completer<void>();
        _gates.add(gate);
        var isCancelled = false;
        await Future.any([
          gate.future,
          abandoned.then((_) => isCancelled = !gate.isCompleted),
        ]);
        if (isCancelled) {
          cancelledCount++;
          return const IceConfigurationUnavailable();
        }
      }
      return onRequest(remoteSessionId, number);
    } finally {
      _inFlight--;
    }
  }

  /// Lets everything held back be answered now.
  void release() {
    isHolding = false;
    for (final gate in _gates) {
      if (!gate.isCompleted) gate.complete();
    }
    _gates.clear();
  }
}
