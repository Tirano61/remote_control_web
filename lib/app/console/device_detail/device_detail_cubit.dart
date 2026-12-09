import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/error/failure.dart';
import '../device_board/device_board_cubit.dart';
import '../device_board/device_board_entry.dart';

part 'device_detail_state.dart';

/// Which device the detail shows, and what the console knows about it.
///
/// It owns no data and makes no request. It follows [DeviceBoardCubit] — which
/// is itself derived from `GET /devices`, `GET /support-requests` and
/// `GET /remote-sessions/current` — and picks the row of the selected device.
/// So the detail and the board can never disagree: same presence, same
/// assistance, same action, from the same reads. Realtime reaches it the way it
/// reaches the board, through the reloads the console coordinator already
/// triggers; nothing here touches the socket and nothing polls.
///
/// Choosing another device replaces everything at once: no field of the
/// previous device survives a [open] of a different id.
///
/// Closing it cancels its only subscription.
class DeviceDetailCubit extends Cubit<DeviceDetailState> {
  DeviceDetailCubit({required DeviceBoardCubit deviceBoardCubit})
    : _board = deviceBoardCubit,
      super(const DeviceDetailState()) {
    _subscription = deviceBoardCubit.stream.listen(_onBoardChanged);
  }

  final DeviceBoardCubit _board;
  StreamSubscription<DeviceBoardState>? _subscription;

  /// Whether the board subscription is still open. Exposed for tests.
  bool get isListening => _subscription != null;

  /// Shows the detail of the device whose internal id is [deviceId].
  void open(String deviceId) {
    if (isClosed) return;
    final previous = state.deviceId == deviceId ? state.entry : null;
    emit(_derive(_board.state, deviceId, previous));
  }

  /// Back to the board.
  void dismiss() {
    if (isClosed || !state.isOpen) return;
    emit(const DeviceDetailState());
  }

  void _onBoardChanged(DeviceBoardState board) {
    final deviceId = state.deviceId;
    if (isClosed || deviceId == null) return;
    final next = _derive(board, deviceId, state.entry);
    if (next != state) emit(next);
  }

  /// [lastKnown] is the row this same device had before, kept only to name a
  /// device that is no longer listed. It never comes from another device.
  static DeviceDetailState _derive(
    DeviceBoardState board,
    String deviceId,
    DeviceBoardEntry? lastKnown,
  ) {
    switch (board.status) {
      case DeviceBoardStatus.loading:
        return DeviceDetailState(
          deviceId: deviceId,
          status: DeviceDetailStatus.loading,
          entry: lastKnown,
        );
      case DeviceBoardStatus.failure:
        return DeviceDetailState(
          deviceId: deviceId,
          status: DeviceDetailStatus.unavailable,
          entry: lastKnown,
          loadFailure: board.loadFailure,
        );
      case DeviceBoardStatus.loaded:
        final current = _find(board.entries, deviceId);
        if (current == null) {
          return DeviceDetailState(
            deviceId: deviceId,
            status: DeviceDetailStatus.missing,
            entry: lastKnown,
          );
        }
        return DeviceDetailState(
          deviceId: deviceId,
          status: DeviceDetailStatus.available,
          entry: current,
          isAssistanceKnown: board.isAssistanceKnown,
          assigningRequestId: board.assigningRequestId,
          refreshFailure: board.refreshFailure,
          isRefreshing: board.isRefreshing,
        );
    }
  }

  static DeviceBoardEntry? _find(List<DeviceBoardEntry> entries, String id) {
    for (final entry in entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  @override
  Future<void> close() {
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    return super.close();
  }
}
