import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/error/failure.dart';
import '../../../../../core/error/result.dart';
import '../../../../../core/pagination/paged_result.dart';
import '../../../../auth/domain/entities/user_role.dart';
import '../../../domain/entities/user_list_request.dart';
import '../../../domain/usecases/load_users.dart';

part 'user_list_state.dart';

/// The list of accounts: one query, and the one page the backend answered for it.
///
/// The search, the filters and the pages are the backend's. Changing any of them
/// drops the rows on screen — they belong to another query — and asks again from
/// page 1.
///
/// Late answers: every request gets a generation number, and only the newest
/// one is applied. Nothing is applied after [close] either, so a response that
/// arrives once the session ended goes nowhere.
///
/// There is no polling and the backend announces nothing about accounts: the
/// list is read when it is opened, after an operation of this console, and when
/// the administrator asks.
class UserListCubit extends Cubit<UserListState> {
  UserListCubit({
    required LoadUsers loadUsers,
    Duration searchDelay = defaultSearchDelay,
  }) : _loadUsers = loadUsers,
       _searchDelay = searchDelay,
       super(const UserListState());

  static const Duration defaultSearchDelay = Duration(milliseconds: 350);

  final LoadUsers _loadUsers;
  final Duration _searchDelay;

  int _generation = 0;
  Timer? _searchTimer;

  /// Reads the query on screen again.
  Future<void> refresh() => _fetch(state.request);

  void searchChanged(String text) {
    if (isClosed || text == state.searchText) return;
    _searchTimer?.cancel();
    emit(state.withSearchText(text));
    // Clearing the box is one decision, not the middle of a word.
    if (text.isEmpty) {
      _filter(state.request.filters);
    } else {
      _searchTimer = Timer(_searchDelay, () => _filter(state.request.filters));
    }
  }

  void roleSelected(UserRole? role) =>
      _filter(state.request.filters.copyWith(role: () => role));

  void activitySelected(bool? isActive) =>
      _filter(state.request.filters.copyWith(isActive: () => isActive));

  void filtersCleared() => showOnly('');

  /// Looks for [search] among every account, whatever was being shown.
  void showOnly(String search) {
    if (isClosed) return;
    _searchTimer?.cancel();
    emit(state.withSearchText(search));
    _query(UserFilters(search: search));
  }

  void pageRequested(int page) => _query(
    state.request.filters,
    page: page.clamp(PagedResult.minPage, PagedResult.maxPage),
  );

  void pageSizeChanged(int limit) {
    if (limit != state.request.limit) {
      _query(state.request.filters, limit: limit);
    }
  }

  /// Applies [filters] together with whatever is typed by now.
  void _filter(UserFilters filters) {
    if (isClosed) return;
    _searchTimer?.cancel();
    final complete = filters.copyWith(search: state.searchText);
    if (complete != state.request.filters) _query(complete);
  }

  void _query(
    UserFilters filters, {
    int page = PagedResult.minPage,
    int? limit,
  }) => unawaited(
    _fetch(
      UserListRequest(
        filters: filters,
        page: page,
        limit: limit ?? state.request.limit,
      ),
    ),
  );

  Future<void> _fetch(UserListRequest request) async {
    if (isClosed) return;
    final generation = ++_generation;
    // Rows stay only while they answer this very query: a refresh.
    final rows = request == state.request ? state.result : null;
    emit(
      UserListState(
        searchText: state.searchText,
        request: request,
        status: rows == null ? UserListStatus.loading : UserListStatus.loaded,
        result: rows,
        isRefreshing: rows != null,
      ),
    );

    final answer = await _loadUsers(request);
    // Superseded by a newer query, or the list is gone.
    if (isClosed || generation != _generation) return;

    switch (answer) {
      case Success<UserPage>(value: final page) when page.isBeyondLastPage:
        // Its last row is gone: the last page there is now. Each turn asks for
        // a lower one, so it ends.
        pageRequested(page.lastPage);
      case Success<UserPage>(value: final page):
        emit(
          UserListState(
            searchText: state.searchText,
            request: request,
            status: UserListStatus.loaded,
            result: page,
          ),
        );
      case Failed<UserPage>(:final failure):
        emit(
          UserListState(
            searchText: state.searchText,
            request: request,
            status: rows == null
                ? UserListStatus.failure
                : UserListStatus.loaded,
            result: rows,
            failure: failure,
          ),
        );
    }
  }

  @override
  Future<void> close() {
    _searchTimer?.cancel();
    // A closed cubit keeps its last state: no account stays in it.
    if (!isClosed) emit(const UserListState());
    return super.close();
  }
}
