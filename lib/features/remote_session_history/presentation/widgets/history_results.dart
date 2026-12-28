import 'package:flutter/material.dart';

import '../../../devices/presentation/widgets/device_alias_label.dart';
import '../../../remote_session/domain/entities/remote_session_status.dart';
import '../../domain/entities/remote_session_history_entry.dart';
import '../../domain/time/local_calendar.dart';
import '../format/history_labels.dart';

/// The rows of one page, in the backend's order (`createdAt` descending).
///
/// A table from [tableBreakpoint]; below it, one card per assistance so that
/// nothing is cut on a narrow window.
class HistoryResults extends StatelessWidget {
  const HistoryResults({
    required this.entries,
    required this.calendar,
    required this.showTechnician,
    required this.onViewDetail,
    this.showDevice = true,
    super.key,
  });

  /// Available width from which the rows are laid out as a table.
  static const double tableBreakpoint = 900;

  /// The same without the two device columns, which leaves room for a table
  /// in a narrower block — the history column of the device detail.
  static const double tableBreakpointWithoutDevice = 640;

  final List<RemoteSessionHistoryEntry> entries;
  final LocalCalendar calendar;
  final bool showTechnician;

  /// `false` where every row is of the same device — the device detail — so
  /// the name and public id would only repeat themselves.
  final bool showDevice;
  final ValueChanged<RemoteSessionHistoryEntry> onViewDetail;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final breakpoint = showDevice
            ? tableBreakpoint
            : tableBreakpointWithoutDevice;
        if (constraints.maxWidth >= breakpoint) {
          return Column(
            key: const Key('history_table'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TableHeader(
                showTechnician: showTechnician,
                showDevice: showDevice,
              ),
              const Divider(height: 1),
              for (final entry in entries) ...[
                _TableRow(
                  entry: entry,
                  calendar: calendar,
                  showTechnician: showTechnician,
                  showDevice: showDevice,
                  onViewDetail: () => onViewDetail(entry),
                ),
                const Divider(height: 1),
              ],
            ],
          );
        }
        return Column(
          key: const Key('history_cards'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final entry in entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _EntryCard(
                  entry: entry,
                  calendar: calendar,
                  showTechnician: showTechnician,
                  showDevice: showDevice,
                  onViewDetail: () => onViewDetail(entry),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Column widths of the table, as flex factors.
class _Columns {
  static const int date = 15;
  static const int device = 18;
  static const int publicId = 11;
  static const int technician = 15;
  static const int duration = 12;
  static const int status = 11;
  static const int endedBy = 11;
  static const int action = 13;
}

class _TableHeader extends StatelessWidget {
  const _TableHeader({required this.showTechnician, required this.showDevice});

  final bool showTechnician;
  final bool showDevice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.4,
    );
    Widget cell(int flex, String text) => Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(text, style: style, overflow: TextOverflow.ellipsis),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          cell(_Columns.date, 'FECHA Y HORA'),
          if (showDevice) ...[
            cell(_Columns.device, 'DISPOSITIVO'),
            cell(_Columns.publicId, 'ID PÚBLICO'),
          ],
          if (showTechnician) cell(_Columns.technician, 'TÉCNICO'),
          cell(_Columns.duration, 'DURACIÓN'),
          cell(_Columns.status, 'ESTADO'),
          cell(_Columns.endedBy, 'FINALIZADA POR'),
          const Spacer(flex: _Columns.action),
        ],
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({
    required this.entry,
    required this.calendar,
    required this.showTechnician,
    required this.showDevice,
    required this.onViewDetail,
  });

  final RemoteSessionHistoryEntry entry;
  final LocalCalendar calendar;
  final bool showTechnician;
  final bool showDevice;
  final VoidCallback onViewDetail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget cell(int flex, Widget child) => Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: child,
      ),
    );
    Widget text(String value, {TextStyle? style}) =>
        Text(value, style: style, overflow: TextOverflow.ellipsis, maxLines: 1);

    return InkWell(
      key: Key('history_row_${entry.id}'),
      onTap: onViewDetail,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            cell(
              _Columns.date,
              text(historyDateTimeLabel(calendar, entry.createdAt)),
            ),
            if (showDevice) ...[
              cell(
                _Columns.device,
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text(
                      entry.device.displayName,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (entry.device.alias case final alias?)
                      DeviceAliasLabel(alias, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              cell(
                _Columns.publicId,
                text(
                  entry.device.publicId,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
            if (showTechnician)
              cell(_Columns.technician, text(entry.technician.displayName)),
            cell(_Columns.duration, _DurationText(entry: entry)),
            cell(
              _Columns.status,
              Align(
                alignment: Alignment.centerLeft,
                child: HistoryStatusChip(status: entry.status),
              ),
            ),
            cell(_Columns.endedBy, text(endedByLabel(entry.endedBy))),
            cell(
              _Columns.action,
              Align(
                alignment: Alignment.centerRight,
                // Near the breakpoints the column is narrower than the
                // button, which cut it to "VER DETALL": it shrinks instead.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: Key('history_detail_button_${entry.id}'),
                    onPressed: onViewDetail,
                    child: const Text('VER DETALLE', softWrap: false),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    required this.entry,
    required this.calendar,
    required this.showTechnician,
    required this.showDevice,
    required this.onViewDetail,
  });

  final RemoteSessionHistoryEntry entry;
  final LocalCalendar calendar;
  final bool showTechnician;
  final bool showDevice;
  final VoidCallback onViewDetail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card.outlined(
      key: Key('history_row_${entry.id}'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    showDevice
                        ? entry.device.displayName
                        : historyDateTimeLabel(calendar, entry.createdAt),
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                HistoryStatusChip(status: entry.status),
              ],
            ),
            if (showDevice) ...[
              if (entry.device.alias case final alias?) DeviceAliasLabel(alias),
              const SizedBox(height: 4),
              Text(
                '${entry.device.publicId} · '
                '${historyDateTimeLabel(calendar, entry.createdAt)}',
                overflow: TextOverflow.ellipsis,
                style: muted,
              ),
            ],
            if (showTechnician)
              Text(
                'Técnico: ${entry.technician.displayName}',
                overflow: TextOverflow.ellipsis,
                style: muted,
              ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.timer_outlined, size: 16),
                    const SizedBox(width: 4),
                    _DurationText(entry: entry),
                  ],
                ),
                Text('Finalizada por: ${endedByLabel(entry.endedBy)}'),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: Key('history_detail_button_${entry.id}'),
                onPressed: onViewDetail,
                child: const Text('VER DETALLE'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The effective duration, or why there is none, in a muted style.
class _DurationText extends StatelessWidget {
  const _DurationText({required this.entry});

  final RemoteSessionHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasValue = entry.activeDurationSeconds != null;
    return Text(
      activeDurationLabel(entry),
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
      style: hasValue
          ? null
          : theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontStyle: FontStyle.italic,
            ),
    );
  }
}

/// Status of a history row. `CONNECTING` and `ACTIVE` look different from
/// each other and from `CLOSED`.
class HistoryStatusChip extends StatelessWidget {
  const HistoryStatusChip({required this.status, super.key});

  final RemoteSessionStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (status.wireValue) {
      'CLOSED' => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
      'ACTIVE' => (scheme.primaryContainer, scheme.onPrimaryContainer),
      'CONNECTING' => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
      _ => (scheme.errorContainer, scheme.onErrorContainer),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        historyStatusLabel(status).toUpperCase(),
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: foreground,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}
