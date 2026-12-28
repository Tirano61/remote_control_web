import 'package:flutter/material.dart';

import '../../../devices/domain/entities/device.dart';
import '../../../devices/domain/search/device_text_match.dart';
import '../../../remote_session/domain/entities/remote_session_status.dart';
import '../../domain/entities/remote_session_history_filters.dart';
import '../../domain/time/local_calendar.dart';
import '../format/history_labels.dart';

/// Filters of the history. Every change is handed to [onChanged] at once and
/// applied by the backend; nothing here filters rows locally.
///
/// The device filter resolves what the technician types — a name or a public
/// id — to a device of `GET /devices`, and only its internal UUID is ever
/// sent. A public id is never used as `deviceId`.
class HistoryFilterBar extends StatelessWidget {
  const HistoryFilterBar({
    required this.filters,
    required this.devices,
    required this.devicesAvailable,
    required this.showTechnicianFilter,
    required this.knownTechnicians,
    required this.zoneLabel,
    required this.today,
    required this.onChanged,
    required this.onCleared,
    super.key,
  });

  final RemoteSessionHistoryFilters filters;

  /// Devices the device filter can resolve to.
  final List<Device> devices;

  /// `false` when `GET /devices` could not be read: the search box says so
  /// instead of looking empty.
  final bool devicesAvailable;

  final bool showTechnicianFilter;
  final List<HistoryTechnicianFilter> knownTechnicians;

  /// `UTC−03:00`: the zone the days are read in.
  final String zoneLabel;

  /// Today in the local calendar: the last day the pickers offer.
  final CalendarDay today;

  final ValueChanged<RemoteSessionHistoryFilters> onChanged;
  final VoidCallback onCleared;

  @override
  Widget build(BuildContext context) {
    final validation = filters.validationMessage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _StatusFilter(
              value: filters.status,
              onChanged: (status) =>
                  onChanged(filters.copyWith(status: status)),
            ),
            _DeviceFilter(
              selected: filters.device,
              devices: devices,
              available: devicesAvailable,
              onSelected: (device) =>
                  onChanged(filters.copyWith(device: () => device)),
            ),
            if (showTechnicianFilter)
              _TechnicianFilter(
                selected: filters.technician,
                known: knownTechnicians,
                onSelected: (technician) =>
                    onChanged(filters.copyWith(technician: () => technician)),
              ),
            _DayButton(
              key: const Key('history_date_from'),
              label: 'Desde',
              value: filters.fromDay,
              today: today,
              onPicked: (day) =>
                  onChanged(filters.copyWith(fromDay: () => day)),
            ),
            _DayButton(
              key: const Key('history_date_to'),
              label: 'Hasta',
              value: filters.toDay,
              today: today,
              onPicked: (day) => onChanged(filters.copyWith(toDay: () => day)),
            ),
            if (!filters.isDefault)
              TextButton.icon(
                key: const Key('history_clear_filters'),
                onPressed: onCleared,
                icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                label: const Text('LIMPIAR FILTROS'),
              ),
          ],
        ),
        if (validation != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              validation,
              key: const Key('history_filter_validation'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (filters.hasDateRange)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Fechas de inicio de la asistencia, en tu zona horaria '
              '($zoneLabel). '
              '«Hasta» incluye el día completo.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

class _StatusFilter extends StatelessWidget {
  const _StatusFilter({required this.value, required this.onChanged});

  final RemoteSessionStatus value;
  final ValueChanged<RemoteSessionStatus> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 230,
      child: DropdownButtonFormField<RemoteSessionStatus>(
        key: const Key('history_status_filter'),
        initialValue: value,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Estado',
          isDense: true,
          border: OutlineInputBorder(),
        ),
        items: [
          for (final status in RemoteSessionHistoryFilters.selectableStatuses)
            DropdownMenuItem(
              value: status,
              child: Text(
                historyStatusFilterLabel(status),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (status) {
          if (status != null) onChanged(status);
        },
      ),
    );
  }
}

/// Search box that resolves a name or a public id to one known device.
///
/// Until a suggestion is picked nothing is sent: free text is never turned
/// into a filter.
class _DeviceFilter extends StatelessWidget {
  const _DeviceFilter({
    required this.selected,
    required this.devices,
    required this.available,
    required this.onSelected,
  });

  final HistoryDeviceFilter? selected;
  final List<Device> devices;
  final bool available;
  final ValueChanged<HistoryDeviceFilter?> onSelected;

  static const int maxSuggestions = 12;

  @override
  Widget build(BuildContext context) {
    final current = selected;
    if (current != null) {
      return InputChip(
        key: const Key('history_device_filter_chip'),
        avatar: const Icon(Icons.tablet_android, size: 18),
        label: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Text(current.label, overflow: TextOverflow.ellipsis),
        ),
        tooltip: 'Quitar el filtro de dispositivo',
        onDeleted: () => onSelected(null),
      );
    }

    return SizedBox(
      width: 280,
      child: Autocomplete<Device>(
        displayStringForOption: (device) =>
            '${device.displayName} · '
            '${device.alias == null ? '' : 'Alias: ${device.alias} · '}'
            '${device.publicId}',
        optionsBuilder: (value) {
          if (normalizeDeviceSearchText(value.text).isEmpty) {
            return const Iterable<Device>.empty();
          }
          return devices
              .where((device) => deviceMatchesText(device, value.text))
              .take(maxSuggestions);
        },
        onSelected: (device) => onSelected(
          HistoryDeviceFilter(
            id: device.id,
            publicId: device.publicId,
            name: device.name,
          ),
        ),
        fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
            TextField(
              key: const Key('history_device_filter'),
              controller: controller,
              focusNode: focusNode,
              enabled: available,
              onSubmitted: (_) => onSubmitted(),
              decoration: InputDecoration(
                labelText: 'Dispositivo',
                hintText: available
                    ? 'Nombre o ID público'
                    : 'Lista de dispositivos no disponible',
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 20),
                border: const OutlineInputBorder(),
              ),
            ),
      ),
    );
  }
}

/// Technicians the history itself has shown.
///
/// This list is built only from authorized history rows: it grows as the `admin`
/// browses, and a row's detail can also set the filter. `GET /auth/users` belongs
/// to the administration of accounts and is not asked for here.
class _TechnicianFilter extends StatelessWidget {
  const _TechnicianFilter({
    required this.selected,
    required this.known,
    required this.onSelected,
  });

  final HistoryTechnicianFilter? selected;
  final List<HistoryTechnicianFilter> known;
  final ValueChanged<HistoryTechnicianFilter?> onSelected;

  @override
  Widget build(BuildContext context) {
    final options = [
      ...known,
      if (selected != null && known.every((t) => t.id != selected!.id))
        selected!,
    ];
    return Tooltip(
      message:
          'Técnicos que aparecen en el historial consultado. El servidor no '
          'ofrece una lista de técnicos.',
      child: SizedBox(
        width: 240,
        child: DropdownButtonFormField<String?>(
          key: const Key('history_technician_filter'),
          initialValue: selected?.id,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Técnico',
            isDense: true,
            border: OutlineInputBorder(),
          ),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('Todos los técnicos'),
            ),
            for (final technician in options)
              DropdownMenuItem<String?>(
                value: technician.id,
                child: Text(technician.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (id) => onSelected(
            id == null ? null : options.firstWhere((t) => t.id == id),
          ),
        ),
      ),
    );
  }
}

class _DayButton extends StatelessWidget {
  const _DayButton({
    required this.label,
    required this.value,
    required this.today,
    required this.onPicked,
    super.key,
  });

  /// First day the picker offers.
  static final CalendarDay firstDay = const CalendarDay(2020, 1, 1);

  final String label;
  final CalendarDay? value;
  final CalendarDay today;
  final ValueChanged<CalendarDay?> onPicked;

  Future<void> _pick(BuildContext context) async {
    final current = value;
    final initial = current == null || current.isAfter(today) ? today : current;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.toPickerDate(),
      firstDate: firstDay.toPickerDate(),
      lastDate: today.toPickerDate(),
      // Calendar only: the typed format follows the platform locale, which
      // would read 01/02 as January 2nd.
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      helpText: label == 'Desde'
          ? 'Primer día incluido'
          : 'Último día incluido',
      cancelText: 'CANCELAR',
      confirmText: 'ACEPTAR',
    );
    if (picked != null) onPicked(CalendarDay.ofWallClock(picked));
  }

  @override
  Widget build(BuildContext context) {
    final current = value;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton.icon(
          onPressed: () => _pick(context),
          icon: const Icon(Icons.calendar_today_outlined, size: 18),
          label: Text(
            current == null ? label : '$label: ${calendarDayLabel(current)}',
          ),
        ),
        if (current != null)
          IconButton(
            key: Key('${(key as ValueKey<String>?)?.value ?? label}_clear'),
            onPressed: () => onPicked(null),
            icon: const Icon(Icons.close, size: 18),
            tooltip: 'Quitar «$label»',
          ),
      ],
    );
  }
}
