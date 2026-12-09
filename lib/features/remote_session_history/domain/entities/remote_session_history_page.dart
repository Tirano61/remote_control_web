import 'package:equatable/equatable.dart';

import 'remote_session_history_entry.dart';

/// One page of `GET /remote-sessions/history`, as the backend paginated it.
///
/// [page] and [total] come from the same database snapshot. The console never
/// paginates locally: it only shows what one response returned.
class RemoteSessionHistoryPage extends Equatable {
  const RemoteSessionHistoryPage({
    required this.items,
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
  });

  /// The rows of this page, `createdAt` descending then `id` descending — the
  /// backend's order, kept as received.
  final List<RemoteSessionHistoryEntry> items;

  /// The page and the page size the backend applied.
  final int page;
  final int limit;

  /// Sessions matching the filters across all pages.
  final int total;

  /// `ceil(total / limit)`; `0` when [total] is `0`.
  final int totalPages;

  bool get isEmpty => items.isEmpty;

  /// Asked for a page past the last one. The backend answers `200` with no
  /// rows and the real totals, so it is not an error: the console offers to go
  /// back to a page that exists.
  bool get isBeyondLastPage => items.isEmpty && page > 1 && page > totalPages;

  bool get hasPrevious => page > 1;

  bool get hasNext => page < totalPages;

  /// The last page that exists, at least 1.
  int get lastPage => totalPages < 1 ? 1 : totalPages;

  /// 1-based position of the first row of this page, for "21–40 de 57".
  int get firstRowNumber => items.isEmpty ? 0 : (page - 1) * limit + 1;

  int get lastRowNumber =>
      items.isEmpty ? 0 : firstRowNumber + items.length - 1;

  @override
  List<Object?> get props => [items, page, limit, total, totalPages];

  @override
  String toString() =>
      'RemoteSessionHistoryPage(page: $page/$totalPages, limit: $limit, '
      'total: $total, items: ${items.length})';
}
