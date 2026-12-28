import 'package:equatable/equatable.dart';

import 'device_diagnostics.dart';

/// A device registered in the backend, as returned by `GET /devices`.
///
/// Only the fields documented in `docs/backend/ENDPOINTS.md` are modelled.
/// Every descriptive field is optional on creation (`POST /devices` accepts an
/// empty body), so it can legitimately come back as `null`.
class Device extends Equatable {
  const Device({
    required this.id,
    required this.publicId,
    required this.isActive,
    required this.isOnline,
    this.name,
    this.alias,
    this.manufacturer,
    this.model,
    this.androidVersion,
    this.appVersion,
    this.createdAt,
    this.updatedAt,
    this.lastConnectedAt,
    this.lastDisconnectedAt,
    this.diagnostics,
  });

  /// Internal UUID. This is the id used by every other endpoint.
  final String id;

  /// Human friendly identifier, e.g. `132-491-092`.
  ///
  /// It is readable out loud by the user of the tablet and is **not** a
  /// credential: it authenticates nothing by itself.
  final String publicId;

  /// Persisted administrative state. Not to be confused with [isOnline].
  final bool isActive;

  /// Realtime presence, computed by the backend on every request.
  ///
  /// The web client never writes nor derives it.
  final bool isOnline;

  /// The administrative name, written by an `admin`.
  final String? name;

  /// The name the person using the tablet gave it, from the tablet or through an
  /// `admin`. Shown next to [name] and [publicId], never instead of them.
  final String? alias;
  final String? manufacturer;
  final String? model;
  final String? androidVersion;

  /// Version declared at activation (`POST /device-enrollment/activate`) or
  /// edited by a technician. The tablet never verifies it: the version
  /// actually installed is [DeviceDiagnostics.appVersion], when reported.
  final String? appVersion;
  final DateTime? createdAt;

  /// Last change of the device record. It does **not** move when the device
  /// connects or disconnects: it is never a connection time.
  final DateTime? updatedAt;

  /// The last time the backend accepted an authenticated `/devices` Socket.IO
  /// connection of the device, as persisted by the backend.
  ///
  /// It also moves when a second socket is accepted while the device was
  /// already ONLINE, so it is not "connected since". `null` when the backend
  /// has no record — never connected since the field exists, or a backend
  /// that does not send it yet.
  final DateTime? lastConnectedAt;

  /// The instant the backend **detected** that the device was left without
  /// valid connections (ONLINE -> OFFLINE).
  ///
  /// Detection, not the drop itself: a silent network loss is noticed by the
  /// heartbeat some seconds later. If the backend process ended without
  /// closing its sockets, no value was written for that presence. `null` when
  /// the backend has no record.
  ///
  /// Neither timestamp is presence: [isOnline] is, and nothing in the client
  /// derives it from them.
  final DateTime? lastDisconnectedAt;

  /// The last diagnostics the tablet published (BACKEND Prompt 41).
  ///
  /// `null` when the backend has none: the tablet never published (its app
  /// predates them, or it never got to), or the backend does not send the
  /// field. Informative only — it is not presence and authorizes nothing.
  final DeviceDiagnostics? diagnostics;

  /// Name to show in lists, falling back to the readable id.
  String get displayName {
    final value = name?.trim();
    return (value == null || value.isEmpty) ? publicId : value;
  }

  @override
  List<Object?> get props => [
    id,
    publicId,
    isActive,
    isOnline,
    name,
    alias,
    manufacturer,
    model,
    androidVersion,
    appVersion,
    createdAt,
    updatedAt,
    lastConnectedAt,
    lastDisconnectedAt,
    diagnostics,
  ];

  @override
  String toString() =>
      'Device(publicId: $publicId, isOnline: $isOnline, isActive: $isActive)';
}
