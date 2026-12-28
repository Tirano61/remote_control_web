import 'package:equatable/equatable.dart';

import '../../../remote_session/domain/entities/remote_session_ended_by.dart';
import '../../../remote_session/domain/entities/remote_session_status.dart';

/// One row of `GET /remote-sessions/history`.
///
/// It is **not** a `RemoteSession`: the backend documents it as a different
/// object (it carries [activeDurationSeconds] and its device has no presence),
/// and the console never feeds it into the live assistance. A row is a record
/// of the past, read only.
class RemoteSessionHistoryEntry extends Equatable {
  const RemoteSessionHistoryEntry({
    required this.id,
    required this.supportRequestId,
    required this.status,
    required this.createdAt,
    required this.device,
    required this.technician,
    this.connectedAt,
    this.endedAt,
    this.endedBy,
    this.activeDurationSeconds,
  });

  /// Remote session UUID.
  final String id;

  /// The support request that authorized the session. Always present.
  final String supportRequestId;

  final RemoteSessionStatus status;

  /// The technician started the assistance (the session was created).
  final DateTime createdAt;

  /// The remote connection was established (`ACTIVE`). `null` if it never got
  /// there.
  final DateTime? connectedAt;

  /// The session closed. `null` while it is live.
  final DateTime? endedAt;

  /// Who closed it. `null` while it is live.
  final RemoteSessionEndedBy? endedBy;

  /// `endedAt - connectedAt` in whole seconds, computed by the backend.
  ///
  /// It excludes the time spent `CONNECTING`, and it is `null` when there is
  /// no real interval: a live session, or one closed before being `ACTIVE`.
  final int? activeDurationSeconds;

  final RemoteSessionHistoryDevice device;
  final RemoteSessionHistoryTechnician technician;

  /// Closed without ever reaching `ACTIVE`: there was no control time at all.
  bool get neverConnected =>
      status == RemoteSessionStatus.closed && connectedAt == null;

  @override
  List<Object?> get props => [
    id,
    supportRequestId,
    status,
    createdAt,
    connectedAt,
    endedAt,
    endedBy,
    activeDurationSeconds,
    device,
    technician,
  ];

  @override
  String toString() =>
      'RemoteSessionHistoryEntry(id: $id, status: ${status.wireValue}, '
      'device: ${device.publicId})';
}

/// The device of a history row: identification only, no presence.
class RemoteSessionHistoryDevice extends Equatable {
  const RemoteSessionHistoryDevice({
    required this.id,
    required this.publicId,
    this.name,
    this.alias,
  });

  /// Internal UUID: the value the `deviceId` filter takes.
  final String id;

  /// Human friendly id, e.g. `132-491-092`. Never sent as a filter.
  final String publicId;

  /// [name] and [alias] are the ones the device has **now**: the backend keeps no
  /// record of the ones it had during the assistance.
  final String? name;
  final String? alias;

  /// Name to show, falling back to the readable id.
  String get displayName {
    final value = name?.trim();
    return (value == null || value.isEmpty) ? publicId : value;
  }

  @override
  List<Object?> get props => [id, publicId, name, alias];
}

/// The technician of a history row: `id` and name only.
class RemoteSessionHistoryTechnician extends Equatable {
  const RemoteSessionHistoryTechnician({required this.id, required this.name});

  /// User UUID: the value the `technicianId` filter takes.
  final String id;

  /// The user's full name.
  final String name;

  String get displayName => name.trim().isEmpty ? 'Técnico sin nombre' : name;

  @override
  List<Object?> get props => [id, name];
}
