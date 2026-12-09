import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/error/failure.dart';
import '../../../features/devices/presentation/bloc/devices/devices_bloc.dart';
import '../../../features/remote_session/presentation/bloc/remote_session/remote_session_bloc.dart';
import '../../../features/support/domain/entities/support_request.dart';
import '../../../features/support/presentation/bloc/support_requests/support_requests_bloc.dart';
import 'activity_summary.dart';
import 'device_board_builder.dart';
import 'device_board_entry.dart';
import 'device_board_query.dart';

part 'device_board_state.dart';

/// Screen state of the device board: the rows, the activity summary, and the
/// technician's search and filter.
///
/// It owns no data. It listens to the three BLoCs that already read REST —
/// [DevicesBloc] (`GET /devices`), [SupportRequestsBloc]
/// (`GET /support-requests`) and [RemoteSessionBloc]
/// (`GET /remote-sessions/current`) — and rebuilds the board from their
/// *current* states whenever any of them changes. So:
///
/// * there is one presence in the console, the one `GET /devices` answered.
///   Realtime keeps reaching the board only through the reloads the console
///   coordinator already triggers; nothing here touches the socket;
/// * the order in which the three emit does not matter — every rebuild reads
///   all three as they are now — and a response arriving out of order is
///   already discarded upstream, where each BLoC serializes its own GETs;
/// * it never makes a request: searching and filtering work on the list the
///   console already has, and the actions are dispatched to the BLoCs that
///   own them by the widgets.
///
/// Closing it cancels the three subscriptions.
class DeviceBoardCubit extends Cubit<DeviceBoardState> {
  DeviceBoardCubit({
    required DevicesBloc devicesBloc,
    required SupportRequestsBloc supportRequestsBloc,
    required RemoteSessionBloc remoteSessionBloc,
    required String technicianId,
  }) : _devicesBloc = devicesBloc,
       _supportRequestsBloc = supportRequestsBloc,
       _remoteSessionBloc = remoteSessionBloc,
       _technicianId = technicianId,
       super(const DeviceBoardState()) {
    _subscriptions = [
      devicesBloc.stream.listen((_) => _rebuild()),
      supportRequestsBloc.stream.listen((_) => _rebuild()),
      remoteSessionBloc.stream.listen((_) => _rebuild()),
    ];
    _rebuild();
  }

  final DevicesBloc _devicesBloc;
  final SupportRequestsBloc _supportRequestsBloc;
  final RemoteSessionBloc _remoteSessionBloc;
  final String _technicianId;
  late final List<StreamSubscription<Object?>> _subscriptions;

  /// Whether the source subscriptions are still open. Exposed for tests of
  /// the clean-up.
  bool get isListening => _subscriptions.isNotEmpty;

  void searchChanged(String text) {
    if (text == state.query.text) return;
    emit(state.copyWith(query: state.query.copyWith(text: text)));
  }

  void filterSelected(DeviceBoardFilter filter) {
    if (filter == state.query.filter) return;
    emit(state.copyWith(query: state.query.copyWith(filter: filter)));
  }

  /// Back to every device: no text, filter "Todos".
  void queryCleared() {
    if (!state.query.isNarrowed) return;
    emit(state.copyWith(query: const DeviceBoardQuery()));
  }

  /// Stops listening first, then closes: from this call on no source change
  /// can reach [_rebuild], whatever is still queued in the source streams.
  @override
  Future<void> close() {
    final subscriptions = List.of(_subscriptions);
    _subscriptions.clear();
    for (final subscription in subscriptions) {
      unawaited(subscription.cancel());
    }
    return super.close();
  }

  void _rebuild() {
    if (isClosed) return;

    final devicesState = _devicesBloc.state;
    final supportState = _supportRequestsBloc.state;
    final sessionState = _remoteSessionBloc.state;

    final requests = supportState is SupportRequestsLoaded
        ? supportState.requests
        : null;
    // Only a live session is passed on: `RemoteSessionEnding` — FINALIZAR was
    // pressed — and a closed session are not live and never controllable.
    final liveSession = sessionState is RemoteSessionLive
        ? sessionState.session
        : null;

    final entries = devicesState is DevicesLoaded
        ? buildDeviceBoard(
            devices: devicesState.devices,
            requests: requests,
            liveSession: liveSession,
            isSessionVerified: sessionState.isVerified,
            technicianId: _technicianId,
          )
        : const <DeviceBoardEntry>[];

    emit(
      DeviceBoardState(
        status: switch (devicesState) {
          DevicesLoaded() => DeviceBoardStatus.loaded,
          DevicesFailure() => DeviceBoardStatus.failure,
          _ => DeviceBoardStatus.loading,
        },
        entries: entries,
        query: state.query,
        summary: ActivitySummary(
          onlineDevices: devicesState is DevicesLoaded
              ? entries.where((entry) => entry.isOnline).length
              : null,
          offlineDevices: devicesState is DevicesLoaded
              ? entries.where((entry) => !entry.isOnline).length
              : null,
          devicesOutdated:
              devicesState is DevicesLoaded &&
              devicesState.refreshFailure != null,
          pendingRequests: requests == null ? null : _waitingCount(requests),
          ownLiveSessions: switch (sessionState) {
            RemoteSessionLive() => 1,
            RemoteSessionIdle() || RemoteSessionEnding() => 0,
            _ => null,
          },
        ),
        loadFailure: devicesState is DevicesFailure
            ? devicesState.failure
            : null,
        refreshFailure: devicesState is DevicesLoaded
            ? devicesState.refreshFailure
            : null,
        isRefreshing:
            devicesState is DevicesLoaded && devicesState.isRefreshing,
        isAssistanceKnown: requests != null,
        assigningRequestId: supportState is SupportRequestsLoaded
            ? supportState.assigningRequestId
            : null,
      ),
    );
  }

  /// `WAITING` requests, each id counted once.
  static int _waitingCount(List<SupportRequest> requests) => requests
      .where((request) => request.isWaiting)
      .map((request) => request.id)
      .toSet()
      .length;
}
