import 'dart:async';

import 'package:remote_control_web/features/signaling/data/signaling_transport.dart';
import 'package:remote_control_web/features/technician_realtime/data/gateway/realtime_socket_gateway.dart';
import 'package:remote_control_web/features/technician_realtime/domain/client/technician_realtime_client.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/device_presence_updated_notice.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/device_updated_notice.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/join_remote_session_result.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/remote_session_active_notice.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/remote_session_closed_notice.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/remote_session_peer_joined_notice.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/support_request_queue_updated_notice.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/support_request_updated_notice.dart';
import 'package:remote_control_web/features/technician_realtime/domain/entities/technician_realtime_status.dart';

/// Scripted [TechnicianRealtimeClient], and the [SignalingTransport] built on
/// the same object — exactly like production, where one class serves both
/// ports over one socket.
///
/// No socket and no server: the test decides when the connection succeeds,
/// drops or is rejected, what the join is answered with, and what each
/// `webrtc:*` relay is acknowledged with.
class FakeTechnicianRealtimeClient
    implements TechnicianRealtimeClient, SignalingTransport {
  final StreamController<TechnicianRealtimeStatus> _statusController =
      StreamController<TechnicianRealtimeStatus>.broadcast();
  final StreamController<RemoteSessionClosedNotice> _closedController =
      StreamController<RemoteSessionClosedNotice>.broadcast();
  final StreamController<RemoteSessionActiveNotice> _activeController =
      StreamController<RemoteSessionActiveNotice>.broadcast();
  final StreamController<RemoteSessionPeerJoinedNotice> _peerJoinedController =
      StreamController<RemoteSessionPeerJoinedNotice>.broadcast();
  final StreamController<SupportRequestUpdatedNotice>
  _supportRequestUpdatedController =
      StreamController<SupportRequestUpdatedNotice>.broadcast();
  final StreamController<SupportRequestQueueUpdatedNotice>
  _supportRequestQueueUpdatedController =
      StreamController<SupportRequestQueueUpdatedNotice>.broadcast();
  final StreamController<DevicePresenceUpdatedNotice>
  _devicePresenceUpdatedController =
      StreamController<DevicePresenceUpdatedNotice>.broadcast();
  final StreamController<DeviceUpdatedNotice> _deviceUpdatedController =
      StreamController<DeviceUpdatedNotice>.broadcast();

  TechnicianRealtimeStatus _status = const TechnicianRealtimeDisconnected();

  int connectCount = 0;
  int disconnectCount = 0;
  int disposeCount = 0;

  final List<String> joinedSessionIds = [];

  /// Relays that were put on the wire, in order.
  final List<({String event, Map<String, dynamic> payload})> emittedSignaling =
      [];

  /// Set when the transport must behave as if there were no usable socket.
  bool canEmitSignaling = true;

  int forgetJoinedCount = 0;

  /// Answer of the next join. Defaults to an accepted one.
  JoinRemoteSessionResult? joinResult;

  /// Readiness the default accepted join reports.
  ///
  /// `false` is what the backend answers when the technician joins the room
  /// first, which is the normal case and the one that must not start a
  /// negotiation.
  bool peerJoinedOnJoin = false;

  /// Keeps a join in flight so a second trigger can be attempted meanwhile.
  Future<void>? joinGate;

  int _connectionCounter = 0;

  @override
  TechnicianRealtimeStatus get status => _status;

  @override
  Stream<TechnicianRealtimeStatus> get statusChanges =>
      _statusController.stream;

  @override
  Stream<RemoteSessionClosedNotice> get remoteSessionClosed =>
      _closedController.stream;

  @override
  Stream<RemoteSessionActiveNotice> get remoteSessionActivated =>
      _activeController.stream;

  @override
  Stream<SupportRequestUpdatedNotice> get supportRequestUpdated =>
      _supportRequestUpdatedController.stream;

  @override
  Stream<SupportRequestQueueUpdatedNotice> get supportRequestQueueUpdated =>
      _supportRequestQueueUpdatedController.stream;

  @override
  Stream<DevicePresenceUpdatedNotice> get devicePresenceUpdated =>
      _devicePresenceUpdatedController.stream;

  @override
  Stream<DeviceUpdatedNotice> get deviceUpdated =>
      _deviceUpdatedController.stream;

  @override
  Stream<RemoteSessionPeerJoinedNotice> get peerJoined =>
      _peerJoinedController.stream;

  @override
  Future<void> connect() async {
    connectCount++;
    emitStatus(const TechnicianRealtimeConnecting());
  }

  @override
  Future<void> disconnect() async {
    disconnectCount++;
    emitStatus(const TechnicianRealtimeDisconnected());
  }

  @override
  Future<JoinRemoteSessionResult> joinRemoteSession(
    String remoteSessionId,
  ) async {
    joinedSessionIds.add(remoteSessionId);
    final gate = joinGate;
    if (gate != null) await gate;
    final result =
        joinResult ??
        JoinRemoteSessionAccepted(
          remoteSessionId,
          peerJoined: peerJoinedOnJoin,
        );
    // Membership follows the acknowledgement, as it does in the real client.
    _joinedRemoteSessionId = result is JoinRemoteSessionAccepted
        ? result.remoteSessionId
        : null;
    return result;
  }

  @override
  void forgetJoinedRemoteSession() {
    forgetJoinedCount++;
    _joinedRemoteSessionId = null;
  }

  // --- SignalingTransport -------------------------------------------------

  String? _joinedRemoteSessionId;

  final StreamController<SignalingWireEvent> _signalingController =
      StreamController<SignalingWireEvent>.broadcast();

  void Function(Object? ack)? _pendingRelayAck;

  @override
  String? get joinedRemoteSessionId => _joinedRemoteSessionId;

  @override
  Stream<SignalingWireEvent> get signalingEvents => _signalingController.stream;

  @override
  bool emitSignaling(
    String event,
    Map<String, dynamic> payload,
    void Function(Object? ack) onAck,
  ) {
    if (!canEmitSignaling) return false;
    emittedSignaling.add((event: event, payload: payload));
    _pendingRelayAck = onAck;
    return true;
  }

  @override
  Future<void> dispose() async {
    disposeCount++;
    await _statusController.close();
    await _closedController.close();
    await _activeController.close();
    await _peerJoinedController.close();
    await _supportRequestUpdatedController.close();
    await _supportRequestQueueUpdatedController.close();
    await _devicePresenceUpdatedController.close();
    await _deviceUpdatedController.close();
    await _signalingController.close();
  }

  // --- test helpers -------------------------------------------------------

  void emitStatus(TechnicianRealtimeStatus status) {
    _status = status;
    if (!_statusController.isClosed) _statusController.add(status);
  }

  /// A successful handshake. Every call is a different connection, exactly like
  /// a real reconnection.
  void emitConnected() {
    _connectionCounter++;
    emitStatus(TechnicianRealtimeConnected(_connectionCounter));
  }

  /// The connection dropped. Rooms die with it.
  void emitReconnecting() {
    _joinedRemoteSessionId = null;
    emitStatus(const TechnicianRealtimeReconnecting());
  }

  /// The backend closed the socket on purpose (`io server disconnect`), as it
  /// does when an admin deactivates the technician. Rooms die with it, and
  /// Socket.IO does not reconnect on its own.
  void emitServerDisconnected() {
    _joinedRemoteSessionId = null;
    emitStatus(const TechnicianRealtimeServerDisconnected());
  }

  void emitAuthenticationError() => emitStatus(
    const TechnicianRealtimeConnectionError(isAuthenticationError: true),
  );

  void emitNetworkError() => emitStatus(
    const TechnicianRealtimeConnectionError(isAuthenticationError: false),
  );

  /// Puts the socket in a signaling room without going through a join.
  void joinRoom(String remoteSessionId) =>
      _joinedRemoteSessionId = remoteSessionId;

  /// Answers the acknowledgement of the last relay.
  void answerRelayAck(Object? ack) => _pendingRelayAck?.call(ack);

  /// A `webrtc:*` event arriving from the backend.
  void emitSignalingEvent(String event, Object? data) {
    if (_signalingController.isClosed) return;
    _signalingController.add((event: event, data: data));
  }

  /// `remote-session:peer-joined`: the tablet entered the signaling room.
  void emitPeerJoined(String remoteSessionId) {
    if (_peerJoinedController.isClosed) return;
    _peerJoinedController.add(
      RemoteSessionPeerJoinedNotice(remoteSessionId: remoteSessionId),
    );
  }

  /// `remote-session:active`: the backend moved a session to `ACTIVE`.
  void emitRemoteSessionActive(String remoteSessionId) {
    if (_activeController.isClosed) return;
    _activeController.add(
      RemoteSessionActiveNotice(remoteSessionId: remoteSessionId),
    );
  }

  /// `support-request:updated`: the tablet answered an assigned request.
  void emitSupportRequestUpdated(String supportRequestId) {
    if (_supportRequestUpdatedController.isClosed) return;
    _supportRequestUpdatedController.add(
      SupportRequestUpdatedNotice(supportRequestId: supportRequestId),
    );
  }

  /// `support-request:queue-updated`: the shared `WAITING` queue changed.
  void emitSupportRequestQueueUpdated(String supportRequestId) {
    if (_supportRequestQueueUpdatedController.isClosed) return;
    _supportRequestQueueUpdatedController.add(
      SupportRequestQueueUpdatedNotice(supportRequestId: supportRequestId),
    );
  }

  /// `device:presence-updated`: the effective presence of a device changed.
  /// Which way is deliberately not said, exactly like the real payload.
  void emitDevicePresenceUpdated(String deviceId) {
    if (_devicePresenceUpdatedController.isClosed) return;
    _devicePresenceUpdatedController.add(
      DevicePresenceUpdatedNotice(deviceId: deviceId),
    );
  }

  /// `device:updated`: the stored data of a device changed. What changed is
  /// deliberately not said, exactly like the real payload.
  void emitDeviceUpdated(String deviceId) {
    if (_deviceUpdatedController.isClosed) return;
    _deviceUpdatedController.add(DeviceUpdatedNotice(deviceId: deviceId));
  }

  void emitRemoteSessionClosed(
    String remoteSessionId, {
    String? endedBy = 'DEVICE',
  }) {
    if (_closedController.isClosed) return;
    _closedController.add(
      RemoteSessionClosedNotice(
        remoteSessionId: remoteSessionId,
        endedBy: endedBy,
      ),
    );
  }
}

/// Scripted [RealtimeSocketGateway] standing in for Socket.IO.
///
/// It records what the client subscribed to and lets the test fire each
/// callback, so the whole connection lifecycle can be exercised without a
/// server.
class FakeRealtimeSocketGateway implements RealtimeSocketGateway {
  FakeRealtimeSocketGateway({required this.url, required this.auth});

  final String url;
  final RealtimeAuthProvider auth;

  @override
  bool isConnected = false;

  int connectCount = 0;
  int disconnectCount = 0;
  int disposeCount = 0;

  final List<({String event, Map<String, dynamic> payload})> emitted = [];

  void Function()? _onConnect;
  void Function(Object? reason)? _onDisconnect;
  void Function(Object? error)? _onConnectError;
  void Function()? _onReconnectAttempt;
  final Map<String, void Function(Object? data)> _eventHandlers = {};

  /// How many handlers were registered per event on this gateway, so a test
  /// can prove a listener is not registered twice.
  final Map<String, int> eventRegistrations = {};
  void Function(Object? ack)? _pendingAck;

  /// Every acknowledgement callback, in emission order, so a test can answer
  /// an older emission after a newer one.
  final List<void Function(Object? ack)> acks = [];

  @override
  void onConnect(void Function() handler) => _onConnect = handler;

  @override
  void onDisconnect(void Function(Object? reason) handler) =>
      _onDisconnect = handler;

  @override
  void onConnectError(void Function(Object? error) handler) =>
      _onConnectError = handler;

  @override
  void onReconnectAttempt(void Function() handler) =>
      _onReconnectAttempt = handler;

  @override
  void onEvent(String event, void Function(Object? data) handler) {
    eventRegistrations[event] = (eventRegistrations[event] ?? 0) + 1;
    _eventHandlers[event] = handler;
  }

  @override
  void connect() => connectCount++;

  @override
  void disconnect() {
    disconnectCount++;
    isConnected = false;
  }

  @override
  void emitWithAck(
    String event,
    Map<String, dynamic> payload,
    void Function(Object? ack) onAck,
  ) {
    emitted.add((event: event, payload: payload));
    _pendingAck = onAck;
    acks.add(onAck);
  }

  @override
  void dispose() {
    disposeCount++;
    isConnected = false;
  }

  // --- test helpers -------------------------------------------------------

  /// The handshake succeeded.
  void completeHandshake() {
    isConnected = true;
    _onConnect?.call();
  }

  /// The connection dropped; Socket.IO would start retrying.
  void dropConnection([Object? reason = 'transport close']) {
    isConnected = false;
    _onDisconnect?.call(reason);
  }

  void reportConnectError(Object? error) => _onConnectError?.call(error);

  void reportReconnectAttempt() => _onReconnectAttempt?.call();

  void emitServerEvent(String event, Object? data) =>
      _eventHandlers[event]?.call(data);

  /// Answers the acknowledgement of the last emission.
  void answerAck(Object? ack) => _pendingAck?.call(ack);

  /// Answers the acknowledgement of the emission at [index].
  void answerAckAt(int index, Object? ack) => acks[index](ack);

  /// The backend closed the socket on purpose. Socket.IO destroys it and does
  /// not reconnect.
  void closeFromServer() => dropConnection('io server disconnect');

  /// The handshake `auth` map the gateway would put on the wire.
  Future<Map<String, dynamic>> currentAuth() => auth();
}

/// Records every gateway the client builds, so the test can drive them.
class RecordingGatewayFactory {
  final List<FakeRealtimeSocketGateway> gateways = [];

  FakeRealtimeSocketGateway get last => gateways.last;

  RealtimeSocketGateway call({
    required String url,
    required RealtimeAuthProvider auth,
  }) {
    final gateway = FakeRealtimeSocketGateway(url: url, auth: auth);
    gateways.add(gateway);
    return gateway;
  }
}
