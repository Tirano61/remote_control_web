import 'package:equatable/equatable.dart';

/// The `device:updated` notification of the `/technicians` namespace:
/// `{ "deviceId": "..." }`.
///
/// The stored data of that device changed: its alias, or what an `admin`
/// edited. **An invalidation, never the state**: it says neither what changed
/// nor the new value, and REST answers with both.
///
/// It never affects an assistance. Its session, its room and its WebRTC
/// connection are the same: only texts are painted again.
class DeviceUpdatedNotice extends Equatable {
  const DeviceUpdatedNotice({required this.deviceId});

  /// Internal `Device.id`.
  final String deviceId;

  @override
  List<Object?> get props => [deviceId];

  @override
  String toString() => 'DeviceUpdatedNotice(deviceId: $deviceId)';
}
