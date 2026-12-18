import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../domain/entities/remote_session_history_filters.dart';
import '../../domain/entities/remote_session_history_page.dart';
import '../../domain/entities/remote_session_history_request.dart';
import '../../domain/time/local_calendar.dart';
import '../../domain/usecases/load_remote_session_history.dart';

part 'remote_session_history_event.dart';
part 'remote_session_history_state.dart';

/// Owns the history screen: the filters, the page, and the one page of rows
/// the backend returned for exactly those.
///
/// Every filter, page and page size is applied by the backend. Changing any of
/// them drops the rows on screen at once — they belonged to another query — and
/// asks again from page 1 (or from the page asked for).
///
/// Late answers: every request gets a generation number, and only the answer
/// of the newest one is applied. An older response, a failure included, that
/// arrives after a newer request started is dropped, so the screen can never
/// show rows of a filter that is no longer selected. Nothing is applied after
/// [close] either: leaving the console, a logout or a revocation disposes this
/// BLoC with the console, and a response still on its way goes nowhere.
///
/// Freshness: there is no polling. The history is re-read when the technician
/// asks (ACTUALIZAR, REINTENTAR) and when [invalidations] says their own
/// session changed. While the screen is hidden that only marks the rows as
/// stale; they are re-read the next time it is shown. Invalidations that
/// arrive while a request is in flight are coalesced into a single reload once
/// it ends.
///
/// It never touches the live assistance: it knows no `RemoteSessionBloc`, only
/// a stream that says "something changed".
///
/// [initialFilters] lets a screen scope it from the start — the device detail
/// opens one per device, already filtered by that device's `deviceId` — so the
/// first read is already the scoped one and nothing unscoped is ever fetched.
class RemoteSessionHistoryBloc
    extends Bloc<RemoteSessionHistoryEvent, RemoteSessionHistoryState> {
  RemoteSessionHistoryBloc({
    required LoadRemoteSessionHistory loadHistory,
    required LocalCalendar calendar,
    required bool canFilterByTechnician,
    Stream<Object?>? invalidations,
    RemoteSessionHistoryFilters initialFilters =
        const RemoteSessionHistoryFilters(),
  }) : _loadHistory = loadHistory,
       _calendar = calendar,
       super(
         RemoteSessionHistoryState(
           canFilterByTechnician: canFilterByTechnician,
           // A `tecnico` never sends `technicianId`, not even from here.
           filters: canFilterByTechnician
               ? initialFilters
               : initialFilters.copyWith(technician: () => null),
         ),
       ) {
    on<RemoteSessionHistoryShown>(_onShown);
    on<RemoteSessionHistoryHidden>(_onHidden);
    on<RemoteSessionHistoryFiltersChanged>(_onFiltersChanged);
    on<RemoteSessionHistoryFiltersCleared>(_onFiltersCleared);
    on<RemoteSessionHistoryPageRequested>(_onPageRequested);
    on<RemoteSessionHistoryPageSizeChanged>(_onPageSizeChanged);
    on<RemoteSessionHistoryRefreshRequested>(_onRefreshRequested);
    on<RemoteSessionHistoryInvalidated>(_onInvalidated);
    on<RemoteSessionHistoryScopeChanged>(_onScopeChanged);
    _invalidations = invalidations?.listen(
      (_) => add(const RemoteSessionHistoryInvalidated()),
    );
  }

  final LoadRemoteSessionHistory _loadHistory;
  final LocalCalendar _calendar;
  StreamSubscription<Object?>? _invalidations;

  /// Bumped by every request. Only the answer of the current one is applied.
  int _generation = 0;

  /// The current generation has not answered yet.
  bool _isLoading = false;

  /// An invalidation arrived while [_isLoading]: read once more when it ends.
  bool _reloadQueued = false;

  /// Whether the history is on screen.
  bool _isVisible = false;

  Future<void> _onShown(
    RemoteSessionHistoryShown event,
    Emitter<RemoteSessionHistoryState> emit,
  ) async {
    _isVisible = true;
    if (state.status == RemoteSessionHistoryStatus.initial) {
      await _fetch(emit);
    } else if (state.isStale) {
      // A request still in flight may have been read before the change.
      if (_isLoading) {
        _reloadQueued = true;
      } else {
        await _fetch(emit);
      }
    }
  }

  void _onHidden(
    RemoteSessionHistoryHidden event,
    Emitter<RemoteSessionHistoryState> emit,
  ) {
    _isVisible = false;
  }

  Future<void> _onFiltersChanged(
    RemoteSessionHistoryFiltersChanged event,
    Emitter<RemoteSessionHistoryState> emit,
  ) async {
    final filters = state.canFilterByTechnician
        ? event.filters
        // A `tecnico` never sends `technicianId`: the backend already scopes
        // the history to them, and another id would only be a `403`.
        : event.filters.copyWith(technician: () => null);
    if (filters == state.filters &&
        state.status != RemoteSessionHistoryStatus.initial) {
      return;
    }
    emit(state.copyWith(filters: filters, page: 1));
    await _fetch(emit);
  }

  Future<void> _onFiltersCleared(
    RemoteSessionHistoryFiltersCleared event,
    Emitter<RemoteSessionHistoryState> emit,
  ) async {
    if (state.filters.isDefault && state.page == 1) return;
    emit(state.copyWith(filters: const RemoteSessionHistoryFilters(), page: 1));
    await _fetch(emit);
  }

  Future<void> _onPageRequested(
    RemoteSessionHistoryPageRequested event,
    Emitter<RemoteSessionHistoryState> emit,
  ) async {
    final page = event.page.clamp(
      RemoteSessionHistoryRequest.minPage,
      RemoteSessionHistoryRequest.maxPage,
    );
    if (page == state.page &&
        state.status == RemoteSessionHistoryStatus.loaded) {
      return;
    }
    emit(state.copyWith(page: page));
    await _fetch(emit);
  }

  Future<void> _onPageSizeChanged(
    RemoteSessionHistoryPageSizeChanged event,
    Emitter<RemoteSessionHistoryState> emit,
  ) async {
    if (!RemoteSessionHistoryRequest.pageSizes.contains(event.limit) ||
        event.limit == state.limit) {
      return;
    }
    emit(state.copyWith(limit: event.limit, page: 1));
    await _fetch(emit);
  }

  Future<void> _onRefreshRequested(
    RemoteSessionHistoryRefreshRequested event,
    Emitter<RemoteSessionHistoryState> emit,
  ) => _fetch(emit);

  /// Starts over: rows, filters and names of technicians were read with another
  /// authorization, and so was whatever is still on its way.
  Future<void> _onScopeChanged(
    RemoteSessionHistoryScopeChanged event,
    Emitter<RemoteSessionHistoryState> emit,
  ) async {
    if (event.canFilterByTechnician == state.canFilterByTechnician) return;
    _generation++;
    _isLoading = false;
    _reloadQueued = false;
    emit(
      RemoteSessionHistoryState(
        canFilterByTechnician: event.canFilterByTechnician,
        limit: state.limit,
      ),
    );
    if (_isVisible) await _fetch(emit);
  }

  Future<void> _onInvalidated(
    RemoteSessionHistoryInvalidated event,
    Emitter<RemoteSessionHistoryState> emit,
  ) async {
    // Never read: the first time the screen opens it reads anyway.
    if (state.status == RemoteSessionHistoryStatus.initial) return;
    if (!_isVisible) {
      if (!state.isStale) emit(state.copyWith(isStale: true));
      return;
    }
    if (_isLoading) {
      _reloadQueued = true;
      return;
    }
    await _fetch(emit);
  }

  /// Reads the page described by the current state.
  ///
  /// The rows on screen are kept only when they are the answer to this very
  /// query — a refresh. Otherwise they are dropped before the request leaves.
  Future<void> _fetch(Emitter<RemoteSessionHistoryState> emit) async {
    final generation = ++_generation;
    _reloadQueued = false;

    final filters = state.filters;
    final invalid = filters.validationMessage;
    if (invalid != null) {
      _isLoading = false;
      emit(
        state.copyWith(
          status: RemoteSessionHistoryStatus.failure,
          result: () => null,
          resultKey: () => null,
          failure: () => ValidationFailure(invalid),
          refreshFailure: () => null,
          isRefreshing: false,
          isStale: false,
        ),
      );
      return;
    }

    final request = _requestFor(state);
    final key = state.queryKey;
    final keepRows = state.result != null && state.resultKey == key;
    _isLoading = true;
    emit(
      keepRows
          ? state.copyWith(
              status: RemoteSessionHistoryStatus.loaded,
              isRefreshing: true,
              refreshFailure: () => null,
              isStale: false,
            )
          : state.copyWith(
              status: RemoteSessionHistoryStatus.loading,
              result: () => null,
              resultKey: () => null,
              failure: () => null,
              refreshFailure: () => null,
              isRefreshing: false,
              isStale: false,
            ),
    );

    final outcome = await _loadHistory(request);
    // Superseded by a newer request, or the console went away.
    if (isClosed || generation != _generation) return;
    _isLoading = false;

    switch (outcome) {
      case Success(:final value):
        emit(
          state.copyWith(
            status: RemoteSessionHistoryStatus.loaded,
            result: () => value,
            resultKey: () => key,
            failure: () => null,
            refreshFailure: () => null,
            isRefreshing: false,
            knownTechnicians: _mergeTechnicians(value),
          ),
        );
      case Failed(:final failure):
        emit(
          keepRows
              ? state.copyWith(
                  status: RemoteSessionHistoryStatus.loaded,
                  isRefreshing: false,
                  refreshFailure: () => failure,
                )
              : state.copyWith(
                  status: RemoteSessionHistoryStatus.failure,
                  result: () => null,
                  resultKey: () => null,
                  failure: () => failure,
                  isRefreshing: false,
                ),
        );
    }

    if (_reloadQueued && _isVisible) {
      await _fetch(emit);
    }
  }

  RemoteSessionHistoryRequest _requestFor(RemoteSessionHistoryState state) {
    final filters = state.filters;
    final range = filters.instantRange(_calendar);
    return RemoteSessionHistoryRequest(
      page: state.page,
      limit: state.limit,
      status: filters.status,
      deviceId: filters.device?.id,
      technicianId: state.canFilterByTechnician ? filters.technician?.id : null,
      dateFrom: range.dateFrom,
      dateTo: range.dateTo,
    );
  }

  /// Technicians seen in authorized history rows: the only legitimate source
  /// of technician names, since the backend has no endpoint to list them.
  List<HistoryTechnicianFilter> _mergeTechnicians(
    RemoteSessionHistoryPage page,
  ) {
    if (!state.canFilterByTechnician) return const [];
    final byId = {
      for (final technician in state.knownTechnicians)
        technician.id: technician,
    };
    for (final entry in page.items) {
      byId[entry.technician.id] = HistoryTechnicianFilter.fromEntry(
        entry.technician,
      );
    }
    final merged = byId.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return List.unmodifiable(merged);
  }

  /// Whether it still follows [invalidations]. Exposed for tests of the
  /// clean-up.
  bool get isListening => _invalidations != null;

  /// Stops following the invalidations first — synchronously, so that no
  /// change of the session can queue an event from this call on — and then
  /// closes. The cancellation is not awaited: a cancelled subscription
  /// delivers nothing more, and waiting for its future would only delay the
  /// close.
  @override
  Future<void> close() {
    final subscription = _invalidations;
    _invalidations = null;
    if (subscription != null) unawaited(subscription.cancel());
    return super.close();
  }
}
