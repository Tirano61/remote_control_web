part of 'remote_session_history_bloc.dart';

sealed class RemoteSessionHistoryEvent extends Equatable {
  const RemoteSessionHistoryEvent();

  @override
  List<Object?> get props => const [];
}

/// The history came on screen. The first time, it is read.
final class RemoteSessionHistoryShown extends RemoteSessionHistoryEvent {
  const RemoteSessionHistoryShown();
}

/// The technician went back to the panel. Nothing is cancelled: the history
/// keeps its rows for when it comes back.
final class RemoteSessionHistoryHidden extends RemoteSessionHistoryEvent {
  const RemoteSessionHistoryHidden();
}

/// Any filter changed. Back to page 1.
final class RemoteSessionHistoryFiltersChanged
    extends RemoteSessionHistoryEvent {
  const RemoteSessionHistoryFiltersChanged(this.filters);

  final RemoteSessionHistoryFilters filters;

  @override
  List<Object?> get props => [filters];
}

/// Back to the default listing: closed sessions, no filter, page 1.
final class RemoteSessionHistoryFiltersCleared
    extends RemoteSessionHistoryEvent {
  const RemoteSessionHistoryFiltersCleared();
}

final class RemoteSessionHistoryPageRequested
    extends RemoteSessionHistoryEvent {
  const RemoteSessionHistoryPageRequested(this.page);

  final int page;

  @override
  List<Object?> get props => [page];
}

/// One of [RemoteSessionHistoryRequest.pageSizes]. Back to page 1.
final class RemoteSessionHistoryPageSizeChanged
    extends RemoteSessionHistoryEvent {
  const RemoteSessionHistoryPageSizeChanged(this.limit);

  final int limit;

  @override
  List<Object?> get props => [limit];
}

/// ACTUALIZAR or REINTENTAR: the same query, read again.
final class RemoteSessionHistoryRefreshRequested
    extends RemoteSessionHistoryEvent {
  const RemoteSessionHistoryRefreshRequested();
}

/// The account gained or lost the `admin` scope of the history while signed in.
final class RemoteSessionHistoryScopeChanged extends RemoteSessionHistoryEvent {
  const RemoteSessionHistoryScopeChanged({required this.canFilterByTechnician});

  final bool canFilterByTechnician;

  @override
  List<Object?> get props => [canFilterByTechnician];
}

/// The technician's own session changed (created, activated, closed): the
/// rows may be out of date.
final class RemoteSessionHistoryInvalidated extends RemoteSessionHistoryEvent {
  const RemoteSessionHistoryInvalidated();
}
