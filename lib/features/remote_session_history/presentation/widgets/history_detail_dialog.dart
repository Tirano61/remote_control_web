import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../auth/presentation/widgets/session_dialog.dart';
import '../../../remote_session/domain/entities/remote_session_ended_by.dart';
import '../../domain/entities/remote_session_history_entry.dart';
import '../../domain/time/local_calendar.dart';
import '../format/history_labels.dart';
import 'history_results.dart';

/// What the detail lets the technician do next. Both narrow the history; no
/// action reaches the session itself.
class HistoryDetailActions {
  const HistoryDetailActions({
    this.onFilterByDevice,
    this.onFilterByTechnician,
  });

  /// `null` where the history is already that of one device — the device
  /// detail — and the action would lead nowhere new.
  final ValueChanged<RemoteSessionHistoryEntry>? onFilterByDevice;

  /// `admin` only.
  final ValueChanged<RemoteSessionHistoryEntry>? onFilterByTechnician;
}

/// Opens the detail of [entry].
///
/// It is built from the history row itself, which the backend already
/// authorized for this user: `GET /remote-sessions/:id` is never called,
/// because its ownership rule is stricter than the history's and an `admin`
/// would be refused — or, worse, tempted to widen it.
Future<void> showHistoryDetailDialog(
  BuildContext context, {
  required RemoteSessionHistoryEntry entry,
  required LocalCalendar calendar,
  required bool showTechnician,
  required HistoryDetailActions actions,
}) => showSessionDialog<void>(
  context,
  // Nothing is lost by a click outside: it only shows a row.
  barrierDismissible: true,
  builder: (context) => HistoryDetailDialog(
    entry: entry,
    calendar: calendar,
    showTechnician: showTechnician,
    actions: actions,
  ),
);

class HistoryDetailDialog extends StatelessWidget {
  const HistoryDetailDialog({
    required this.entry,
    required this.calendar,
    required this.showTechnician,
    required this.actions,
    super.key,
  });

  final RemoteSessionHistoryEntry entry;
  final LocalCalendar calendar;
  final bool showTechnician;
  final HistoryDetailActions actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 600;
    String when(DateTime? value, String missing) =>
        value == null ? missing : historyPreciseDateTimeLabel(calendar, value);

    final onFilterByDevice = actions.onFilterByDevice;
    final onFilterByTechnician = actions.onFilterByTechnician;

    return Dialog(
      key: const Key('history_detail_dialog'),
      insetPadding: EdgeInsets.symmetric(
        horizontal: narrow ? 12 : 40,
        vertical: 24,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Detalle de la asistencia',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  HistoryStatusChip(status: entry.status),
                  IconButton(
                    key: const Key('history_detail_close_icon'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                    tooltip: 'Cerrar',
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Group(
                      title: 'Dispositivo',
                      children: [
                        _Field(
                          'Nombre',
                          entry.device.name?.trim().isNotEmpty == true
                              ? entry.device.name!
                              : 'Sin nombre',
                        ),
                        _Field(
                          'Alias actual',
                          entry.device.alias ?? 'Sin alias',
                          note:
                              'El nombre y el alias son los que el dispositivo '
                              'tiene ahora, no los que tenía durante la '
                              'asistencia.',
                        ),
                        _Field(
                          'ID público',
                          entry.device.publicId,
                          copyable: true,
                        ),
                      ],
                    ),
                    if (showTechnician)
                      _Group(
                        title: 'Técnico',
                        children: [
                          _Field('Nombre', entry.technician.displayName),
                        ],
                      ),
                    _Group(
                      title: 'Asistencia',
                      children: [
                        _Field('Estado', historyStatusLabel(entry.status)),
                        _Field(
                          'Creación de la sesión',
                          historyPreciseDateTimeLabel(
                            calendar,
                            entry.createdAt,
                          ),
                        ),
                        _Field(
                          'Inicio de la conexión efectiva',
                          when(
                            entry.connectedAt,
                            entry.status.isLive
                                ? 'Todavía no conectada'
                                : kNeverConnectedLabel,
                          ),
                        ),
                        _Field(
                          'Finalización',
                          when(entry.endedAt, 'Sin finalizar'),
                        ),
                        _Field(
                          'Duración efectiva',
                          activeDurationLabel(entry),
                          note:
                              'Desde la conexión efectiva hasta el cierre. '
                              'No incluye el tiempo de conexión inicial.',
                        ),
                        _Field(
                          'Finalizada por',
                          endedByLabel(entry.endedBy),
                          note: entry.endedBy == RemoteSessionEndedBy.system
                              ? kSystemCloseNote
                              : null,
                        ),
                      ],
                    ),
                    _Group(
                      title: 'Identificadores',
                      children: [
                        _Field('ID de sesión', entry.id, copyable: true),
                        _Field(
                          'ID de solicitud',
                          entry.supportRequestId,
                          copyable: true,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (onFilterByDevice != null)
                    TextButton.icon(
                      key: const Key('history_detail_filter_device'),
                      onPressed: () {
                        Navigator.of(context).pop();
                        onFilterByDevice(entry);
                      },
                      icon: const Icon(Icons.tablet_android, size: 18),
                      label: const Text('VER ASISTENCIAS DE ESTE DISPOSITIVO'),
                    ),
                  if (onFilterByTechnician != null)
                    TextButton.icon(
                      key: const Key('history_detail_filter_technician'),
                      onPressed: () {
                        Navigator.of(context).pop();
                        onFilterByTechnician(entry);
                      },
                      icon: const Icon(Icons.person_outline, size: 18),
                      label: const Text('VER ASISTENCIAS DE ESTE TÉCNICO'),
                    ),
                  FilledButton(
                    key: const Key('history_detail_close'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('CERRAR'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title.toUpperCase(),
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.value, {this.note, this.copyable = false});

  final String label;
  final String value;
  final String? note;
  final bool copyable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labelText = Text(label, style: muted);
          final valueText = Row(
            children: [
              Expanded(child: SelectableText(value)),
              if (copyable)
                IconButton(
                  onPressed: () =>
                      Clipboard.setData(ClipboardData(text: value)),
                  icon: const Icon(Icons.copy, size: 16),
                  tooltip: 'Copiar',
                  visualDensity: VisualDensity.compact,
                ),
            ],
          );
          final noteText = note == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(note!, style: muted),
                );
          if (constraints.maxWidth < 420) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [labelText, valueText, ?noteText],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 190,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: labelText,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [valueText, ?noteText],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
