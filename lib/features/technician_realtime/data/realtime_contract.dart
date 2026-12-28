/// Wire level constants of the `/technicians` namespace.
///
/// Copied from `docs/backend/REALTIME.md`; they are the contract, so they live
/// in exactly one place and are asserted by the contract tests.
class TechnicianRealtimeContract {
  const TechnicianRealtimeContract._();

  /// Namespace consumed by `remote_control_web`. The `/devices` namespace is
  /// for the tablet and is never opened from here.
  static const String namespace = '/technicians';

  /// Handshake field carrying the User JWT: `auth.token`.
  ///
  /// Nothing else in the handshake is read by the backend, and no `email`,
  /// `userId`, `technicianId` or `roles` is ever sent: identity comes from the
  /// validated token only.
  static const String authTokenField = 'token';

  /// Generic message the namespace middleware answers with when the handshake
  /// is rejected. The reason is deliberately not disclosed.
  static const String unauthorizedConnectErrorMessage = 'Unauthorized';

  /// The `disconnect` reason Socket.IO reports when the **server** closed the
  /// socket on purpose. `docs/backend/REALTIME.md` ("Technician deactivation")
  /// documents it as what every tab of a deactivated technician sees, after
  /// `remote-session:closed`. Socket.IO never reconnects on its own after it.
  ///
  /// It is a Socket.IO protocol value, not an application code, and it proves
  /// nothing by itself: REST, or the next handshake, says whether the user is
  /// still authorized.
  static const String serverDisconnectReason = 'io server disconnect';

  /// Client to server. Mandatory before any `webrtc:*` event.
  static const String joinEvent = 'remote-session:join';

  /// Server to client domain notification. Requires no join.
  static const String remoteSessionClosedEvent = 'remote-session:closed';

  /// Server to client domain notification: the backend moved a session to
  /// `ACTIVE` and stamped its `connectedAt`. Requires no join.
  ///
  /// Payload: `{ remoteSessionId }`. It is a trigger for
  /// `GET /remote-sessions/current`, never the state itself — the console
  /// that asked for the activation receives it too.
  static const String remoteSessionActiveEvent = 'remote-session:active';

  /// Server to client domain notification: the tablet accepted, rejected or
  /// cancelled a support request assigned to this technician. Requires no
  /// join and no `RemoteSession`.
  ///
  /// Payload: `{ supportRequestId }`. It carries no status: it is a trigger
  /// for `GET /support-requests`, never the state itself.
  static const String supportRequestUpdatedEvent = 'support-request:updated';

  /// Server to client domain notification: the shared `WAITING` queue changed
  /// — a new request entered it, or one left it because a technician took it
  /// (`ASSIGNED`) or the tablet cancelled it (`CANCELLED`). Requires no join.
  ///
  /// Unlike `support-request:updated`, it reaches every authenticated socket of
  /// the namespace, not only the owner of a request. No transition emits both.
  ///
  /// Payload: `{ supportRequestId }`. Another trigger for
  /// `GET /support-requests`, never the state itself.
  static const String supportRequestQueueUpdatedEvent =
      'support-request:queue-updated';

  /// The only field of `support-request:updated` and of
  /// `support-request:queue-updated`.
  static const String supportRequestIdField = 'supportRequestId';

  /// Server to client domain notification: the effective presence of one
  /// device changed — `OFFLINE -> ONLINE` or `ONLINE -> OFFLINE`. Requires no
  /// join and reaches every authenticated socket of the namespace.
  ///
  /// Payload: `{ deviceId }`. It does **not** say which way the device went:
  /// it is an invalidation, a trigger for `GET /devices` and
  /// `GET /support-requests`, never the state itself.
  static const String devicePresenceUpdatedEvent = 'device:presence-updated';

  /// Server to client domain notification: the stored data of one device
  /// changed — its alias, from the tablet or an `admin`, or any other field an
  /// `admin` edited. Requires no join and reaches every authenticated socket.
  ///
  /// Payload: `{ deviceId }`. It says neither what changed nor the new value: a
  /// trigger for REST that never affects an assistance.
  static const String deviceUpdatedEvent = 'device:updated';

  /// The only field of `device:presence-updated` and `device:updated`: the
  /// internal `Device.id`, never the human-friendly `publicId`.
  static const String deviceIdField = 'deviceId';

  /// Server to client readiness notification: the other end of the session
  /// joined its signaling room after this socket did.
  ///
  /// It is the second half of the readiness contract, the first being the
  /// `peerJoined` flag of the join ACK. Payload: `{ remoteSessionId }`.
  static const String remoteSessionPeerJoinedEvent =
      'remote-session:peer-joined';

  /// The only property `remote-session:join` accepts, and the id carried by
  /// both the join ACK and `remote-session:closed`.
  static const String remoteSessionIdField = 'remoteSessionId';

  /// Join ACK fields.
  static const String joinedField = 'joined';
  static const String errorField = 'error';

  /// Readiness flag of a successful join ACK: whether the other end of the
  /// session is already inside the signaling room.
  ///
  /// It is what tells an offerer that a `webrtc:offer` would reach somebody.
  /// Relaying into an empty room is silently dropped by the backend.
  static const String peerJoinedField = 'peerJoined';

  /// `remote-session:closed` field carrying a `RemoteSessionEndedBy` value.
  static const String endedByField = 'endedBy';

  /// Payload of `remote-session:join`. The participant is never sent: the
  /// backend derives it from the namespace the socket connected through.
  static Map<String, dynamic> joinPayload(String remoteSessionId) => {
    remoteSessionIdField: remoteSessionId,
  };

  /// Handshake `auth` map.
  static Map<String, dynamic> authPayload(String token) => {
    authTokenField: token,
  };
}
