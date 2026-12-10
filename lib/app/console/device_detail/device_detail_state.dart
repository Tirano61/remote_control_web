part of 'device_detail_cubit.dart';

enum DeviceDetailStatus {
  /// No device selected: the board is on screen.
  closed,

  /// The first `GET /devices` has not answered yet.
  loading,

  /// The device is in the last `GET /devices`; [DeviceDetailState.entry] is
  /// its current row.
  available,

  /// The device is not in the last `GET /devices`: it does not exist (any
  /// more). [DeviceDetailState.entry], if any, is only the last row seen, to
  /// name it — its presence and assistance are no longer current.
  missing,

  /// `GET /devices` could not be read at all.
  unavailable,
}

/// What the device detail renders. Derived, never authoritative.
class DeviceDetailState extends Equatable {
  const DeviceDetailState({
    this.deviceId,
    this.status = DeviceDetailStatus.closed,
    this.entry,
    this.isAssistanceKnown = false,
    this.assigningRequestId,
    this.loadFailure,
    this.refreshFailure,
    this.isRefreshing = false,
  });

  /// Internal UUID of the selected device. The only value the history
  /// filter and every action take.
  final String? deviceId;

  final DeviceDetailStatus status;

  /// The device's row of the board: current while [isCurrent], the last one
  /// seen otherwise.
  final DeviceBoardEntry? entry;

  /// Whether the support queue was read, so "sin solicitud" is a fact rather
  /// than a guess.
  final bool isAssistanceKnown;

  /// The `assign` in flight anywhere on the console, if any.
  final String? assigningRequestId;

  /// Why `GET /devices` could not be read, when [status] is
  /// [DeviceDetailStatus.unavailable].
  final Failure? loadFailure;

  /// The last refresh of `GET /devices` failed: [entry] is the previous one.
  final Failure? refreshFailure;

  final bool isRefreshing;

  bool get isOpen => deviceId != null;

  /// [entry] is the device as the last `GET /devices` listed it. Only then
  /// are its presence, its assistance and its action shown.
  bool get isCurrent => status == DeviceDetailStatus.available && entry != null;

  @override
  List<Object?> get props => [
    deviceId,
    status,
    entry,
    isAssistanceKnown,
    assigningRequestId,
    loadFailure,
    refreshFailure,
    isRefreshing,
  ];
}
