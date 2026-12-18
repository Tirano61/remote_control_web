part of 'user_list_cubit.dart';

enum UserListStatus {
  /// Never shown, never read.
  initial,

  /// A query is in flight and there are no rows for it yet.
  loading,

  /// [UserListState.result] answers the current query.
  loaded,

  /// The current query could not be read; no rows are shown.
  failure,
}

class UserListState extends Equatable {
  const UserListState({
    this.searchText = '',
    this.request = const UserListRequest(
      filters: UserFilters.none(),
      page: PagedResult.minPage,
      limit: PagedResult.defaultLimit,
    ),
    this.status = UserListStatus.initial,
    this.result,
    this.isRefreshing = false,
    this.failure,
  });

  /// What is in the search box. It becomes part of [request] a moment after the
  /// last key, so that typing a name is one query and not one per letter.
  final String searchText;

  /// The query on screen: filters, page and page size.
  final UserListRequest request;

  final UserListStatus status;

  /// The page the backend returned for [request], and only for it.
  final UserPage? result;

  /// The same query is being read again; its rows stay meanwhile.
  final bool isRefreshing;

  /// With [result]: why it could not be refreshed. Without it: why there is none.
  final Failure? failure;

  bool get isBusy => status == UserListStatus.loading || isRefreshing;

  UserListState withSearchText(String text) => UserListState(
    searchText: text,
    request: request,
    status: status,
    result: result,
    isRefreshing: isRefreshing,
    failure: failure,
  );

  @override
  List<Object?> get props => [
    searchText,
    request,
    status,
    result,
    isRefreshing,
    failure,
  ];
}
