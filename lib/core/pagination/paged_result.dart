import 'package:equatable/equatable.dart';

/// One page of a collection the **backend** filters, sorts and paginates.
///
/// [page] and [total] come from the same database snapshot. The console never
/// paginates locally: it only shows what one response returned.
class PagedResult<T> extends Equatable {
  const PagedResult({
    required this.items,
    required this.page,
    required this.limit,
    required this.total,
    required this.totalPages,
  });

  /// Bounds of the contract, the same for every paginated endpoint.
  static const int minPage = 1;
  static const int maxPage = 10000;
  static const int defaultLimit = 20;

  /// Page sizes offered on screen, all within the contract's 1–100.
  static const List<int> pageSizes = [20, 50, 100];

  /// The rows of this page, in the backend's order.
  final List<T> items;

  /// The page and the page size the backend applied.
  final int page;
  final int limit;

  /// Everything matching the filters, across all pages.
  final int total;

  /// `ceil(total / limit)`; `0` when [total] is `0`.
  final int totalPages;

  bool get isEmpty => items.isEmpty;

  /// Asked for a page past the last one. The backend answers `200` with no
  /// rows and the real totals, so it is not an error: there is a page that
  /// exists to go back to.
  bool get isBeyondLastPage => items.isEmpty && page > 1 && page > totalPages;

  bool get hasPrevious => page > minPage;

  bool get hasNext => page < totalPages && page < maxPage;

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
      '$runtimeType(page: $page/$totalPages, limit: $limit, '
      'total: $total, items: ${items.length})';
}
