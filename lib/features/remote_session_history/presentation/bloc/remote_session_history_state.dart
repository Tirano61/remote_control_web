part of 'remote_session_history_bloc.dart';

enum RemoteSessionHistoryStatus {
  /// Never shown, never read.
  initial,

  /// A query is in flight and there are no rows for it yet.
  loading,

  /// [RemoteSessionHistoryState.result] answers the current query.
  loaded,

  /// The current query could not be read; no rows are shown.
  failure,
}

/// The query a result answered: filters, page and page size.
typedef RemoteSessionHistoryQueryKey = ({
  RemoteSessionHistoryFilters filters,
  int page,
  int limit,
});

class RemoteSessionHistoryState extends Equatable {
  const RemoteSessionHistoryState({
    required this.canFilterByTechnician,
    this.filters = const RemoteSessionHistoryFilters(),
    this.page = RemoteSessionHistoryRequest.minPage,
    this.limit = RemoteSessionHistoryRequest.defaultLimit,
    this.status = RemoteSessionHistoryStatus.initial,
    this.result,
    this.resultKey,
    this.isRefreshing = false,
    this.failure,
    this.refreshFailure,
    this.isStale = false,
    this.knownTechnicians = const [],
  });

  /// `admin` scope: the backend lists every technician and accepts
  /// `technicianId`. UI only — the backend decides from the token.
  final bool canFilterByTechnician;

  final RemoteSessionHistoryFilters filters;
  final int page;
  final int limit;
  final RemoteSessionHistoryStatus status;

  /// The page the backend returned for [resultKey]. It is only ever shown
  /// while [resultKey] is the current query.
  final RemoteSessionHistoryPage? result;
  final RemoteSessionHistoryQueryKey? resultKey;

  /// The same query is being read again; its rows stay on screen meanwhile.
  final bool isRefreshing;

  /// Why the current query has no rows.
  final Failure? failure;

  /// Why the last refresh failed. The rows of that same query stay.
  final Failure? refreshFailure;

  /// The technician's own session changed while the history was hidden.
  final bool isStale;

  /// Technicians seen in the rows received so far (`admin` only).
  final List<HistoryTechnicianFilter> knownTechnicians;

  RemoteSessionHistoryQueryKey get queryKey =>
      (filters: filters, page: page, limit: limit);

  /// The rows to show: those of the current query, or none.
  RemoteSessionHistoryPage? get visibleResult =>
      resultKey == queryKey ? result : null;

  bool get isLoading => status == RemoteSessionHistoryStatus.loading;

  /// Watched by the console: an [AuthFailure] ends the session.
  Failure? get lastFailure => failure ?? refreshFailure;

  RemoteSessionHistoryState copyWith({
    RemoteSessionHistoryFilters? filters,
    int? page,
    int? limit,
    RemoteSessionHistoryStatus? status,
    RemoteSessionHistoryPage? Function()? result,
    RemoteSessionHistoryQueryKey? Function()? resultKey,
    bool? isRefreshing,
    Failure? Function()? failure,
    Failure? Function()? refreshFailure,
    bool? isStale,
    List<HistoryTechnicianFilter>? knownTechnicians,
  }) => RemoteSessionHistoryState(
    canFilterByTechnician: canFilterByTechnician,
    filters: filters ?? this.filters,
    page: page ?? this.page,
    limit: limit ?? this.limit,
    status: status ?? this.status,
    result: result == null ? this.result : result(),
    resultKey: resultKey == null ? this.resultKey : resultKey(),
    isRefreshing: isRefreshing ?? this.isRefreshing,
    failure: failure == null ? this.failure : failure(),
    refreshFailure: refreshFailure == null
        ? this.refreshFailure
        : refreshFailure(),
    isStale: isStale ?? this.isStale,
    knownTechnicians: knownTechnicians ?? this.knownTechnicians,
  );

  @override
  List<Object?> get props => [
    canFilterByTechnician,
    filters,
    page,
    limit,
    status,
    result,
    resultKey,
    isRefreshing,
    failure,
    refreshFailure,
    isStale,
    knownTechnicians,
  ];
}
