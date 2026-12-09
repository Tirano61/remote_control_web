import 'package:equatable/equatable.dart';

/// The four figures at the top of the console.
///
/// Each one is `null` when it cannot be verified from what the backend
/// answered — a list that has not loaded, or failed — and the console shows a
/// dash instead of a guess. None of them is computed from a realtime event,
/// and none needs a request of its own: they are counted on the lists the
/// console already reads.
class ActivitySummary extends Equatable {
  const ActivitySummary({
    this.onlineDevices,
    this.offlineDevices,
    this.devicesOutdated = false,
    this.pendingRequests,
    this.ownLiveSessions,
  });

  /// Devices with `isOnline: true` in the last `GET /devices`. `GET /devices`
  /// is not paginated, so this is the whole fleet, not a page of it.
  final int? onlineDevices;

  final int? offlineDevices;

  /// The last refresh of `GET /devices` failed: the figures are the previous
  /// ones and may be behind.
  final bool devicesOutdated;

  /// `WAITING` requests in the last `GET /support-requests` — the shared
  /// queue no technician took yet.
  final int? pendingRequests;

  /// Live sessions (`CONNECTING` or `ACTIVE`) of the signed-in technician:
  /// 0 or 1. The backend exposes no one else's sessions, so a global figure is
  /// not available and is not estimated.
  final int? ownLiveSessions;

  @override
  List<Object?> get props => [
    onlineDevices,
    offlineDevices,
    devicesOutdated,
    pendingRequests,
    ownLiveSessions,
  ];
}
