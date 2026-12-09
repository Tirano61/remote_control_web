part of 'device_board_cubit.dart';

enum DeviceBoardStatus {
  /// The first `GET /devices` has not answered yet.
  loading,

  /// The first `GET /devices` failed and there is nothing to show.
  failure,

  /// A device list is available.
  loaded,
}

/// Everything the device board and the activity summary render.
///
/// Derived, never authoritative: it is rebuilt from the current states of
/// [DevicesBloc], [SupportRequestsBloc] and [RemoteSessionBloc] every time one
/// of them changes, plus the technician's own search and filter.
class DeviceBoardState extends Equatable {
  const DeviceBoardState({
    this.status = DeviceBoardStatus.loading,
    this.entries = const [],
    this.query = const DeviceBoardQuery(),
    this.summary = const ActivitySummary(),
    this.loadFailure,
    this.refreshFailure,
    this.isRefreshing = false,
    this.isAssistanceKnown = false,
    this.assigningRequestId,
  });

  final DeviceBoardStatus status;

  /// Every device, one row each, in the backend's order.
  final List<DeviceBoardEntry> entries;

  final DeviceBoardQuery query;

  final ActivitySummary summary;

  /// Why the first load failed, when [status] is [DeviceBoardStatus.failure].
  final Failure? loadFailure;

  /// The last refresh failed; [entries] are the previous ones.
  final Failure? refreshFailure;

  final bool isRefreshing;

  /// Whether the support queue was read, so a row without a request really
  /// has none — rather than none known.
  final bool isAssistanceKnown;

  /// The `assign` call in flight, if any. One at a time, console-wide.
  final String? assigningRequestId;

  /// Rows matching the search and the filter.
  List<DeviceBoardEntry> get visible => query.apply(entries);

  Map<DeviceBoardFilter, int> get counts => query.countsByFilter(entries);

  bool get isAssigning => assigningRequestId != null;

  DeviceBoardState copyWith({
    DeviceBoardStatus? status,
    List<DeviceBoardEntry>? entries,
    DeviceBoardQuery? query,
    ActivitySummary? summary,
    Failure? loadFailure,
    Failure? refreshFailure,
    bool? isRefreshing,
    bool? isAssistanceKnown,
    String? assigningRequestId,
  }) => DeviceBoardState(
    status: status ?? this.status,
    entries: entries ?? this.entries,
    query: query ?? this.query,
    summary: summary ?? this.summary,
    loadFailure: loadFailure ?? this.loadFailure,
    refreshFailure: refreshFailure ?? this.refreshFailure,
    isRefreshing: isRefreshing ?? this.isRefreshing,
    isAssistanceKnown: isAssistanceKnown ?? this.isAssistanceKnown,
    assigningRequestId: assigningRequestId ?? this.assigningRequestId,
  );

  @override
  List<Object?> get props => [
    status,
    entries,
    query,
    summary,
    loadFailure,
    refreshFailure,
    isRefreshing,
    isAssistanceKnown,
    assigningRequestId,
  ];
}
