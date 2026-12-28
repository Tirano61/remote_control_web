import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../../core/presentation/widgets/console_pagination_bar.dart';
import '../../../../core/presentation/widgets/console_section.dart';
import '../../../devices/domain/entities/device.dart';
import '../../domain/entities/remote_session_history_entry.dart';
import '../../domain/entities/remote_session_history_filters.dart';
import '../../domain/entities/remote_session_history_page.dart';
import '../../domain/time/local_calendar.dart';
import '../bloc/remote_session_history_bloc.dart';
import '../format/history_labels.dart';
import 'history_detail_dialog.dart';
import 'history_filter_bar.dart';
import 'history_results.dart';

/// *Historial de asistencias*: filters, one backend page of rows, pagination
/// and the detail of a row.
///
/// Read only. Nothing on this screen can start, join or close a session: a
/// closed assistance offers no way back into it.
class RemoteSessionHistorySection extends StatelessWidget {
  const RemoteSessionHistorySection({
    required this.devices,
    required this.devicesAvailable,
    required this.calendar,
    required this.now,
    super.key,
  });

  /// Devices the device filter can resolve a name or public id to.
  final List<Device> devices;
  final bool devicesAvailable;

  final LocalCalendar calendar;

  /// The moment the screen is built, for "today" and the zone label.
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<RemoteSessionHistoryBloc, RemoteSessionHistoryState>(
      builder: (context, state) {
        final bloc = context.read<RemoteSessionHistoryBloc>();
        final showTechnician = state.canFilterByTechnician;
        final zoneLabel = utcOffsetLabel(calendar.offsetAt(now));

        void changeFilters(RemoteSessionHistoryFilters filters) =>
            bloc.add(RemoteSessionHistoryFiltersChanged(filters));

        void openDetail(RemoteSessionHistoryEntry entry) =>
            showHistoryDetailDialog(
              context,
              entry: entry,
              calendar: calendar,
              showTechnician: showTechnician,
              actions: HistoryDetailActions(
                onFilterByDevice: (entry) => changeFilters(
                  bloc.state.filters.copyWith(
                    device: () => HistoryDeviceFilter.fromEntry(entry.device),
                  ),
                ),
                onFilterByTechnician: showTechnician
                    ? (entry) => changeFilters(
                        bloc.state.filters.copyWith(
                          technician: () => HistoryTechnicianFilter.fromEntry(
                            entry.technician,
                          ),
                        ),
                      )
                    : null,
              ),
            );

        return ConsoleSection(
          key: const Key('history_section'),
          title: 'Historial de asistencias',
          subtitle: showTechnician
              ? 'Asistencias de todos los técnicos · horas en $zoneLabel'
              : 'Tus asistencias · horas en $zoneLabel',
          trailing: FilledButton.tonalIcon(
            key: const Key('history_refresh_button'),
            onPressed: state.isLoading || state.isRefreshing
                ? null
                : () => bloc.add(const RemoteSessionHistoryRefreshRequested()),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('ACTUALIZAR'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HistoryFilterBar(
                filters: state.filters,
                devices: devices,
                devicesAvailable: devicesAvailable,
                showTechnicianFilter: showTechnician,
                knownTechnicians: state.knownTechnicians,
                zoneLabel: zoneLabel,
                today: CalendarDay.ofWallClock(calendar.wallClock(now)),
                onChanged: changeFilters,
                onCleared: () =>
                    bloc.add(const RemoteSessionHistoryFiltersCleared()),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 3,
                child: state.isRefreshing
                    ? const LinearProgressIndicator(
                        key: Key('history_refreshing'),
                      )
                    : null,
              ),
              if (state.refreshFailure != null) ...[
                const SizedBox(height: 8),
                ConsoleBanner(
                  key: const Key('history_refresh_failure'),
                  message:
                      '${historyFailureMessage(state.refreshFailure!)} Se muestran '
                      'los resultados anteriores de esta misma consulta.',
                  isError: true,
                ),
              ],
              const SizedBox(height: 8),
              _Body(
                state: state,
                calendar: calendar,
                showTechnician: showTechnician,
                onViewDetail: openDetail,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.state,
    required this.calendar,
    required this.showTechnician,
    required this.onViewDetail,
  });

  final RemoteSessionHistoryState state;
  final LocalCalendar calendar;
  final bool showTechnician;
  final ValueChanged<RemoteSessionHistoryEntry> onViewDetail;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<RemoteSessionHistoryBloc>();
    final failure = state.failure;
    final result = state.visibleResult;

    if (failure != null) {
      return _FailureView(
        failure: failure,
        onRetry: () => bloc.add(const RemoteSessionHistoryRefreshRequested()),
        onClearFilters: () =>
            bloc.add(const RemoteSessionHistoryFiltersCleared()),
      );
    }

    if (result == null) {
      return const Padding(
        key: Key('history_loading'),
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Column(
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Cargando historial...'),
          ],
        ),
      );
    }

    if (result.isBeyondLastPage) {
      return _OutOfRangeView(
        result: result,
        onGoTo: (page) => bloc.add(RemoteSessionHistoryPageRequested(page)),
      );
    }

    if (result.isEmpty) {
      if (state.filters.isDefault) {
        return const ConsoleEmptyState(
          key: Key('history_empty'),
          icon: Icons.history,
          message: 'Todavía no hay asistencias registradas.',
        );
      }
      return Column(
        key: const Key('history_no_matches'),
        children: [
          const ConsoleEmptyState(
            icon: Icons.search_off,
            message: 'Ninguna asistencia coincide con los filtros.',
          ),
          TextButton.icon(
            onPressed: () =>
                bloc.add(const RemoteSessionHistoryFiltersCleared()),
            icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
            label: const Text('LIMPIAR FILTROS'),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Once for the page: what identifies a past assistance for good is the
        // public id, and the backend keeps no earlier name nor alias.
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            'El nombre y el alias son los que cada dispositivo tiene ahora, no '
            'los que tenía durante la asistencia.',
            key: const Key('history_current_names_note'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        HistoryResults(
          entries: result.items,
          calendar: calendar,
          showTechnician: showTechnician,
          onViewDetail: onViewDetail,
        ),
        const SizedBox(height: 16),
        ConsolePaginationBar(
          keyPrefix: 'history',
          result: result,
          itemsLabel: assistanceCountLabel,
          limit: state.limit,
          isBusy: state.isLoading || state.isRefreshing,
          onPageRequested: (page) =>
              bloc.add(RemoteSessionHistoryPageRequested(page)),
          onPageSizeChanged: (limit) =>
              bloc.add(RemoteSessionHistoryPageSizeChanged(limit)),
        ),
      ],
    );
  }
}

class _FailureView extends StatelessWidget {
  const _FailureView({
    required this.failure,
    required this.onRetry,
    required this.onClearFilters,
  });

  final Failure failure;
  final VoidCallback onRetry;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    // A local validation error: there is nothing to retry, only to fix.
    if (failure is ValidationFailure) {
      return Column(
        key: const Key('history_invalid_filters'),
        children: [
          ConsoleEmptyState(icon: Icons.event_busy, message: failure.message),
          TextButton.icon(
            onPressed: onClearFilters,
            icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
            label: const Text('LIMPIAR FILTROS'),
          ),
        ],
      );
    }
    if (failure is AuthFailure) {
      // The console signs out on its own; this only fills the frame meanwhile.
      return const ConsoleEmptyState(
        key: Key('history_session_expired'),
        icon: Icons.lock_clock,
        message: 'La sesión expiró. Inicia sesión nuevamente.',
      );
    }
    return ConsoleErrorState(
      key: Key('history_failure_${failure.runtimeType}'),
      message: historyFailureMessage(failure),
      onRetry: onRetry,
    );
  }
}

class _OutOfRangeView extends StatelessWidget {
  const _OutOfRangeView({required this.result, required this.onGoTo});

  final RemoteSessionHistoryPage result;
  final ValueChanged<int> onGoTo;

  @override
  Widget build(BuildContext context) {
    final hasRows = result.total > 0;
    return Column(
      key: const Key('history_page_out_of_range'),
      children: [
        ConsoleEmptyState(
          icon: Icons.last_page,
          message: hasRows
              ? 'La página ${result.page} ya no existe: hay '
                    '${result.lastPage} '
                    '${result.lastPage == 1 ? 'página' : 'páginas'} con '
                    '${result.total} '
                    '${result.total == 1 ? 'asistencia' : 'asistencias'}.'
              : 'La página ${result.page} ya no existe: no hay asistencias '
                    'con estos filtros.',
        ),
        FilledButton.tonal(
          key: const Key('history_go_to_valid_page'),
          onPressed: () => onGoTo(result.lastPage),
          child: Text(
            hasRows
                ? 'IR A LA PÁGINA ${result.lastPage}'
                : 'IR A LA PRIMERA PÁGINA',
          ),
        ),
      ],
    );
  }
}

/// User-facing wording of a failure of the history, without any backend
/// detail. Shared by every screen that shows a history.
String historyFailureMessage(Failure failure) => switch (failure) {
  TimeoutFailure() =>
    'El servidor tardó demasiado en responder. Puedes reintentarlo.',
  NetworkFailure() =>
    'No se pudo conectar con el servidor para leer el historial.',
  ForbiddenFailure() => 'Acceso denegado. ${failure.message}',
  AuthFailure() => 'La sesión expiró. Inicia sesión nuevamente.',
  ServerFailure() => 'El servidor no pudo leer el historial en este momento.',
  _ => failure.message,
};
