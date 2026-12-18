import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../../core/presentation/widgets/console_pagination_bar.dart';
import '../../../../core/presentation/widgets/console_section.dart';
import '../../domain/entities/remote_session_history_entry.dart';
import '../../domain/entities/remote_session_history_page.dart';
import '../../domain/time/local_calendar.dart';
import '../bloc/remote_session_history_bloc.dart';
import '../format/history_labels.dart';
import 'history_detail_dialog.dart';
import 'history_results.dart';
import 'remote_session_history_section.dart';

/// *Historial de intervenciones* of one device.
///
/// It reads the [RemoteSessionHistoryBloc] above it, which the device detail
/// creates already scoped to that device's `deviceId`. Nothing here can widen
/// or change that scope: there is no filter bar, no "clear filters", and the
/// detail of a row offers no "filter by device" — the rows are already those of
/// this device. Paging is the backend's, as in the general history.
///
/// Who appears is decided by the backend from the token: a `tecnico` gets only
/// their own interventions on the device, an `admin` those of every technician.
/// No `technicianId` is ever sent from here.
///
/// Read only, like the general history: a closed assistance offers no way back
/// into it, and the detail is built from the authorized row, never from
/// `GET /remote-sessions/:id`.
class DeviceHistorySection extends StatefulWidget {
  const DeviceHistorySection({
    required this.calendar,
    required this.now,
    required this.isVisible,
    this.onOpenFullHistory,
    super.key,
  });

  final LocalCalendar calendar;

  /// The moment the screen is built, for the zone label.
  final DateTime now;

  /// Whether the device detail is on screen. While hidden, a change of the
  /// technician's own session only marks the rows as stale; they are re-read
  /// when it shows again.
  final bool isVisible;

  /// VER HISTORIAL COMPLETO: the general history, filtered by this device.
  final VoidCallback? onOpenFullHistory;

  @override
  State<DeviceHistorySection> createState() => _DeviceHistorySectionState();
}

class _DeviceHistorySectionState extends State<DeviceHistorySection> {
  @override
  void initState() {
    super.initState();
    if (widget.isVisible) _notifyVisibility(true);
  }

  @override
  void didUpdateWidget(covariant DeviceHistorySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isVisible != widget.isVisible) {
      _notifyVisibility(widget.isVisible);
    }
  }

  void _notifyVisibility(bool visible) {
    context.read<RemoteSessionHistoryBloc>().add(
      visible
          ? const RemoteSessionHistoryShown()
          : const RemoteSessionHistoryHidden(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final zoneLabel = utcOffsetLabel(widget.calendar.offsetAt(widget.now));

    return BlocBuilder<RemoteSessionHistoryBloc, RemoteSessionHistoryState>(
      builder: (context, state) {
        final bloc = context.read<RemoteSessionHistoryBloc>();
        final isAdminScope = state.canFilterByTechnician;
        final isBusy = state.isLoading || state.isRefreshing;

        void openDetail(RemoteSessionHistoryEntry entry) =>
            showHistoryDetailDialog(
              context,
              entry: entry,
              calendar: widget.calendar,
              showTechnician: true,
              // Already this device's history, and a technician filter
              // belongs to the general history.
              actions: const HistoryDetailActions(),
            );

        return ConsoleSection(
          key: const Key('device_history_section'),
          title: 'HISTORIAL DE INTERVENCIONES',
          subtitle: isAdminScope
              ? 'Asistencias finalizadas de todos los técnicos con este '
                    'dispositivo · horas en $zoneLabel'
              : 'Tus asistencias finalizadas con este dispositivo · horas en '
                    '$zoneLabel',
          trailing: IconButton(
            key: const Key('device_history_refresh'),
            tooltip: 'Actualizar historial',
            onPressed: isBusy
                ? null
                : () => bloc.add(const RemoteSessionHistoryRefreshRequested()),
            icon: const Icon(Icons.refresh),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 3,
                child: state.isRefreshing
                    ? const LinearProgressIndicator(
                        key: Key('device_history_refreshing'),
                      )
                    : null,
              ),
              if (state.refreshFailure != null) ...[
                const SizedBox(height: 8),
                ConsoleBanner(
                  key: const Key('device_history_refresh_failure'),
                  message:
                      '${historyFailureMessage(state.refreshFailure!)} Se '
                      'muestran los resultados anteriores.',
                  isError: true,
                ),
              ],
              const SizedBox(height: 8),
              _Body(
                state: state,
                calendar: widget.calendar,
                onViewDetail: openDetail,
              ),
              if (widget.onOpenFullHistory != null) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    key: const Key('device_history_open_full'),
                    onPressed: widget.onOpenFullHistory,
                    icon: const Icon(Icons.manage_search, size: 18),
                    label: const Text('VER HISTORIAL COMPLETO'),
                  ),
                ),
              ],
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
    required this.onViewDetail,
  });

  final RemoteSessionHistoryState state;
  final LocalCalendar calendar;
  final ValueChanged<RemoteSessionHistoryEntry> onViewDetail;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<RemoteSessionHistoryBloc>();
    final failure = state.failure;
    final result = state.visibleResult;

    if (failure != null) {
      if (failure is AuthFailure) {
        // The console signs out on its own; this only fills the frame.
        return const ConsoleEmptyState(
          key: Key('device_history_session_expired'),
          icon: Icons.lock_clock,
          message: 'La sesión expiró. Inicia sesión nuevamente.',
        );
      }
      return ConsoleErrorState(
        key: Key('device_history_failure_${failure.runtimeType}'),
        message: historyFailureMessage(failure),
        onRetry: () => bloc.add(const RemoteSessionHistoryRefreshRequested()),
      );
    }

    if (result == null) {
      return const Padding(
        key: Key('device_history_loading'),
        padding: EdgeInsets.symmetric(vertical: 28),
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
      return _OutOfRange(
        result: result,
        onGoTo: (page) => bloc.add(RemoteSessionHistoryPageRequested(page)),
      );
    }

    if (result.isEmpty) {
      return ConsoleEmptyState(
        key: const Key('device_history_empty'),
        icon: Icons.history,
        message: state.canFilterByTechnician
            ? 'Este dispositivo todavía no tiene asistencias finalizadas.'
            : 'Todavía no tienes asistencias finalizadas con este '
                  'dispositivo.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HistoryResults(
          key: const Key('device_history_results'),
          entries: result.items,
          calendar: calendar,
          showTechnician: true,
          showDevice: false,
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

class _OutOfRange extends StatelessWidget {
  const _OutOfRange({required this.result, required this.onGoTo});

  final RemoteSessionHistoryPage result;
  final ValueChanged<int> onGoTo;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('device_history_page_out_of_range'),
    children: [
      ConsoleEmptyState(
        icon: Icons.last_page,
        message: 'La página ${result.page} ya no existe.',
      ),
      FilledButton.tonal(
        key: const Key('device_history_go_to_valid_page'),
        onPressed: () => onGoTo(result.lastPage),
        child: Text('IR A LA PÁGINA ${result.lastPage}'),
      ),
    ],
  );
}
