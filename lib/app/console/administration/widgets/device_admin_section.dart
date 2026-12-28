import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../../core/presentation/widgets/console_filter_group.dart';
import '../../../../core/presentation/widgets/console_search_field.dart';
import '../../../../core/presentation/widgets/console_section.dart';
import '../../../../features/devices/domain/entities/device.dart';
import '../../../../features/devices/presentation/bloc/devices/devices_bloc.dart';
import '../../../../features/remote_session_history/domain/time/local_calendar.dart';
import '../../add_scale_help_button.dart';
import '../device_admin_query.dart';
import '../device_administration_launcher.dart';
import 'device_admin_results.dart';

/// The devices tab of the administration: search, filters, NUEVO DISPOSITIVO and
/// the list.
///
/// The devices are the ones of [DevicesBloc], the same the panel shows: there is
/// no second read nor a second copy of them. It needs a [DeviceAdminQueryCubit]
/// above it.
class DeviceAdminSection extends StatelessWidget {
  const DeviceAdminSection({
    required this.calendar,
    required this.launcher,
    required this.onOpenDetail,
    this.onOpenHelp,
    super.key,
  });

  final LocalCalendar calendar;
  final DeviceAdministrationLauncher launcher;

  /// Opens the detail of the device with this internal id.
  final ValueChanged<String> onOpenDetail;

  /// Opens the help on how to add a scale. No AYUDA without it.
  final VoidCallback? onOpenHelp;

  @override
  Widget build(BuildContext context) => BlocBuilder<DevicesBloc, DevicesState>(
    builder: (context, state) {
      void reload() =>
          context.read<DevicesBloc>().add(const DevicesRefreshRequested());
      void create() => launcher.createDevice(context);
      final isNarrow = MediaQuery.sizeOf(context).width < 480;

      return ConsoleSection(
        key: const Key('device_admin_section'),
        title: 'DISPOSITIVOS',
        subtitle: state is DevicesLoaded ? _subtitle(state.devices) : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onOpenHelp case final onOpenHelp?) ...[
              AddScaleHelpButton(
                buttonKey: const Key('device_admin_help'),
                onPressed: onOpenHelp,
              ),
              const SizedBox(width: 8),
            ],
            FilledButton.icon(
              key: const Key('device_admin_create'),
              onPressed: create,
              icon: const Icon(Icons.add, size: 18),
              label: Text(isNarrow ? 'NUEVO' : 'NUEVO DISPOSITIVO'),
            ),
          ],
        ),
        child: switch (state) {
          DevicesInitial() || DevicesLoading() => const ConsoleLoadingState(),
          DevicesFailure(:final failure) => ConsoleErrorState(
            message:
                'No se pudieron cargar los dispositivos. ${failure.message}',
            onRetry: reload,
          ),
          DevicesLoaded() => _List(
            state: state,
            calendar: calendar,
            launcher: launcher,
            onOpenDetail: onOpenDetail,
            onReload: reload,
          ),
        },
      );
    },
  );

  static String _subtitle(List<Device> devices) {
    final disabled = devices.where((device) => !device.isActive).length;
    final online = devices.where((device) => device.isOnline).length;
    return '${devices.length} '
        '${devices.length == 1 ? 'registrado' : 'registrados'} · '
        '$online online · '
        '$disabled ${disabled == 1 ? 'deshabilitado' : 'deshabilitados'}';
  }
}

class _List extends StatelessWidget {
  const _List({
    required this.state,
    required this.calendar,
    required this.launcher,
    required this.onOpenDetail,
    required this.onReload,
  });

  final DevicesLoaded state;
  final LocalCalendar calendar;
  final DeviceAdministrationLauncher launcher;
  final ValueChanged<String> onOpenDetail;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    final devices = state.devices;
    final refreshFailure = state.refreshFailure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Always there, so the list does not jump on each reload.
        SizedBox(
          height: 3,
          child: state.isRefreshing
              ? const LinearProgressIndicator(
                  key: Key('device_admin_refreshing'),
                )
              : null,
        ),
        if (refreshFailure != null) ...[
          ConsoleErrorState(
            key: const Key('device_admin_refresh_error'),
            message:
                'No se pudo actualizar la lista; se muestra la última '
                'recibida. ${refreshFailure.message}',
            onRetry: onReload,
          ),
          const SizedBox(height: 12),
        ],
        if (devices.isEmpty)
          const ConsoleEmptyState(
            key: Key('device_admin_empty'),
            icon: Icons.tablet_android_outlined,
            message:
                'Todavía no hay dispositivos registrados. Crea el primero con '
                'el botón NUEVO.',
          )
        else
          BlocBuilder<DeviceAdminQueryCubit, DeviceAdminQuery>(
            builder: (context, query) {
              final cubit = context.read<DeviceAdminQueryCubit>();
              final visible = devices
                  .where(query.matches)
                  .toList(growable: false);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConsoleSearchField(
                    text: query.text,
                    hintText:
                        'Buscar por nombre, alias, identificador o modelo',
                    onChanged: cubit.searchChanged,
                    fieldKey: const Key('device_admin_search'),
                    clearKey: const Key('device_admin_search_clear'),
                  ),
                  const SizedBox(height: 12),
                  _Filters(query: query),
                  const SizedBox(height: 14),
                  if (visible.isEmpty)
                    _NoResults(onClear: cubit.cleared)
                  else ...[
                    if (query.isNarrowed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Mostrando ${visible.length} de ${devices.length} '
                          'dispositivos',
                          key: const Key('device_admin_showing'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    DeviceAdminResults(
                      devices: visible,
                      calendar: calendar,
                      launcher: launcher,
                      onOpenDetail: onOpenDetail,
                    ),
                  ],
                ],
              );
            },
          ),
      ],
    );
  }
}

/// Two independent filters, each with its own label: one is what an
/// administrator decided, the other whether the tablet is connected now.
class _Filters extends StatelessWidget {
  const _Filters({required this.query});

  final DeviceAdminQuery query;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DeviceAdminQueryCubit>();
    return Wrap(
      spacing: 28,
      runSpacing: 10,
      children: [
        ConsoleFilterGroup(
          label: 'Estado',
          chips: [
            for (final value in DeviceAdminStatusFilter.values)
              ChoiceChip(
                key: Key('device_admin_status_${value.name}'),
                label: Text(value.label),
                selected: query.status == value,
                onSelected: (_) => cubit.statusSelected(value),
              ),
          ],
        ),
        ConsoleFilterGroup(
          label: 'Presencia',
          chips: [
            for (final value in DeviceAdminPresenceFilter.values)
              ChoiceChip(
                key: Key('device_admin_presence_${value.name}'),
                label: Text(value.label),
                selected: query.presence == value,
                onSelected: (_) => cubit.presenceSelected(value),
              ),
          ],
        ),
      ],
    );
  }
}

class _NoResults extends StatelessWidget {
  const _NoResults({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('device_admin_no_results'),
    children: [
      const ConsoleEmptyState(
        message: 'Ningún dispositivo coincide con la búsqueda y los filtros.',
        icon: Icons.search_off,
      ),
      TextButton.icon(
        key: const Key('device_admin_clear_query'),
        onPressed: onClear,
        icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
        label: const Text('LIMPIAR FILTROS'),
      ),
    ],
  );
}
