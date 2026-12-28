import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../../core/presentation/widgets/console_search_field.dart';
import '../../../../core/presentation/widgets/console_section.dart';
import '../../../../features/devices/presentation/bloc/devices/devices_bloc.dart';
import '../../../../features/remote_session_history/domain/time/local_calendar.dart';
import '../../add_scale_help_button.dart';
import '../device_board_cubit.dart';
import '../device_board_query.dart';
import 'device_board_tile.dart';

/// "DISPOSITIVOS" block of the console: search, quick filters and one row per
/// device.
///
/// Reads [DeviceBoardCubit] for everything it shows. The only events it sends
/// elsewhere are the reloads of [DevicesBloc] (ACTUALIZAR, REINTENTAR) and,
/// from each row, the actions that already existed.
class DeviceBoardSection extends StatelessWidget {
  const DeviceBoardSection({
    required this.calendar,
    required this.onViewAssistance,
    this.onOpenDetail,
    this.onOpenHelp,
    super.key,
  });

  /// The technician's clock, shared with the device detail so both show the
  /// presence timestamps the same way.
  final LocalCalendar calendar;

  /// Brings the open assistance into view.
  final VoidCallback onViewAssistance;

  /// Opens the detail of the device with this internal id.
  final ValueChanged<String>? onOpenDetail;

  /// Opens the help on how to add a scale. No AYUDA without it.
  final VoidCallback? onOpenHelp;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DeviceBoardCubit, DeviceBoardState>(
      builder: (context, state) {
        void reload() =>
            context.read<DevicesBloc>().add(const DevicesRefreshRequested());

        return ConsoleSection(
          key: const Key('device_board_section'),
          title: 'DISPOSITIVOS',
          subtitle: state.status == DeviceBoardStatus.loaded
              ? _subtitle(state)
              : null,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onOpenHelp case final onOpenHelp?)
                AddScaleHelpButton(
                  buttonKey: const Key('device_board_help'),
                  onPressed: onOpenHelp,
                ),
              _RefreshButton(
                isBusy:
                    state.status == DeviceBoardStatus.loading ||
                    state.isRefreshing,
                onPressed: reload,
              ),
            ],
          ),
          child: switch (state.status) {
            DeviceBoardStatus.loading => const ConsoleLoadingState(),
            DeviceBoardStatus.failure => ConsoleErrorState(
              message:
                  'No se pudieron cargar los dispositivos. '
                  '${state.loadFailure?.message ?? ''}',
              onRetry: reload,
            ),
            DeviceBoardStatus.loaded => _Board(
              state: state,
              calendar: calendar,
              onViewAssistance: onViewAssistance,
              onOpenDetail: onOpenDetail,
            ),
          },
        );
      },
    );
  }

  static String _subtitle(DeviceBoardState state) {
    final total = state.entries.length;
    final online = state.summary.onlineDevices ?? 0;
    return '$total ${total == 1 ? 'registrado' : 'registrados'} · '
        '$online ${online == 1 ? 'conectado' : 'conectados'}';
  }
}

class _Board extends StatelessWidget {
  const _Board({
    required this.state,
    required this.calendar,
    required this.onViewAssistance,
    required this.onOpenDetail,
  });

  final DeviceBoardState state;
  final LocalCalendar calendar;
  final VoidCallback onViewAssistance;
  final ValueChanged<String>? onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DeviceBoardCubit>();
    final visible = state.visible;
    final total = state.entries.length;
    // The age of each row's diagnostics is measured when the board is built
    // — on every change of the list — and not continuously: no timer.
    final now = DateTime.now();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state.refreshFailure != null) ...[
          ConsoleBanner(
            key: const Key('device_board_refresh_error'),
            message:
                'No se pudo actualizar la lista; se muestra la última '
                'recibida. ${state.refreshFailure!.message}',
            isError: true,
          ),
          const SizedBox(height: 12),
        ],
        if (total == 0)
          const ConsoleEmptyState(
            key: Key('device_board_empty'),
            message: 'Todavía no hay dispositivos registrados.',
            icon: Icons.tablet_android_outlined,
          )
        else ...[
          ConsoleSearchField(
            text: state.query.text,
            hintText: 'Buscar por nombre, alias, ID, modelo o fabricante',
            onChanged: cubit.searchChanged,
            fieldKey: const Key('device_search_field'),
            clearKey: const Key('device_search_clear'),
          ),
          const SizedBox(height: 12),
          _FilterChips(state: state),
          const SizedBox(height: 14),
          if (visible.isEmpty)
            _NoResults(onClear: cubit.queryCleared)
          else ...[
            if (state.query.isNarrowed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Mostrando ${visible.length} de $total dispositivos',
                  key: const Key('device_board_showing'),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            for (final entry in visible)
              DeviceBoardTile(
                key: ValueKey('device_board_entry_${entry.id}'),
                entry: entry,
                calendar: calendar,
                isAssistanceKnown: state.isAssistanceKnown,
                assigningRequestId: state.assigningRequestId,
                onViewAssistance: onViewAssistance,
                onOpenDetail: onOpenDetail == null
                    ? null
                    : () => onOpenDetail!(entry.id),
                now: now,
              ),
          ],
        ],
      ],
    );
  }
}

class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.state});

  final DeviceBoardState state;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DeviceBoardCubit>();
    final counts = state.counts;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final filter in DeviceBoardFilter.values)
          Tooltip(
            message: _tooltip(filter),
            child: ChoiceChip(
              key: Key('device_filter_${filter.name}'),
              label: Text('${filter.label} (${counts[filter] ?? 0})'),
              selected: state.query.filter == filter,
              onSelected: (_) => cubit.filterSelected(filter),
            ),
          ),
      ],
    );
  }

  static String _tooltip(DeviceBoardFilter filter) => switch (filter) {
    DeviceBoardFilter.all => 'Todos los dispositivos registrados',
    DeviceBoardFilter.online => 'Con conexión vigente con el servidor',
    DeviceBoardFilter.offline => 'Sin conexión vigente con el servidor',
    DeviceBoardFilter.inAssistance =>
      'Con tu asistencia abierta. El servidor no informa las asistencias '
          'de otros técnicos.',
  };
}

class _NoResults extends StatelessWidget {
  const _NoResults({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('device_board_no_results'),
    children: [
      const ConsoleEmptyState(
        message: 'Ningún dispositivo coincide con la búsqueda y el filtro.',
        icon: Icons.search_off,
      ),
      TextButton.icon(
        key: const Key('device_board_clear_query'),
        onPressed: onClear,
        icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
        label: const Text('LIMPIAR FILTROS'),
      ),
    ],
  );
}

class _RefreshButton extends StatelessWidget {
  const _RefreshButton({required this.isBusy, required this.onPressed});

  final bool isBusy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: const Key('devices_refresh_button'),
    onPressed: isBusy ? null : onPressed,
    icon: isBusy
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.refresh, size: 18),
    label: const Text('ACTUALIZAR'),
  );
}
