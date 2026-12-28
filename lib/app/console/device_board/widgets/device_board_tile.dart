import 'package:flutter/material.dart';

import '../../../../core/presentation/widgets/presence_indicator.dart';
import '../../../../features/devices/presentation/widgets/device_alias_label.dart';
import '../../../../features/remote_session_history/domain/time/local_calendar.dart';
import '../device_board_entry.dart';
import '../device_diagnostics_presentation.dart';
import '../device_presence_timestamps.dart';
import 'activity_summary_bar.dart';
import 'device_assistance_widgets.dart';
import 'device_diagnostics_widgets.dart';

/// One device of the board.
///
/// Presence comes from `GET /devices` only. The action is one of the flows the
/// console already had — take the request, start the assistance the tablet
/// accepted, look at the open assistance — dispatched to the BLoC that owns
/// it; nothing here can start an assistance the user did not authorise.
///
/// Tapping the row — anywhere but on its action button — or its VER FICHA
/// button opens the device detail. The action keeps its own tap, so opening the
/// detail never takes a request or starts an assistance.
///
/// Under the public id, one short line gives the persisted presence timestamp
/// that matters for the current presence (the last connection while online,
/// the detected disconnection while offline); its tooltip gives both. It is
/// history: it neither decides the presence nor enables an action.
///
/// When the tablet published diagnostics, one more small line gives its
/// battery, charging state and installed version — only the values known —
/// and warns when the report is not recent. It sits under the presence on a
/// wide row and last, after the action, on a narrow one — beside the detail
/// button when there is no action: it is secondary information, and like the
/// dates it enables nothing.
class DeviceBoardTile extends StatelessWidget {
  const DeviceBoardTile({
    required this.entry,
    required this.calendar,
    required this.isAssistanceKnown,
    required this.assigningRequestId,
    required this.onViewAssistance,
    this.onOpenDetail,
    this.now,
    super.key,
  });

  final DeviceBoardEntry entry;

  /// The technician's clock, the same one the device detail uses.
  final LocalCalendar calendar;

  /// Whether the support queue was read; otherwise the assistance badge is
  /// left out rather than guessed.
  final bool isAssistanceKnown;

  /// The `assign` in flight anywhere on the console, if any.
  final String? assigningRequestId;

  final VoidCallback onViewAssistance;

  /// Opens the detail of this device. `null` leaves the row inert.
  final VoidCallback? onOpenDetail;

  /// When the board was built, to measure the age of the diagnostics.
  /// Defaults to the clock at build time.
  final DateTime? now;

  /// Below this width the row stacks its parts instead of lining them up.
  static const double compactBreakpoint = 620;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final device = entry.device;
    final builtAt = now ?? DateTime.now();
    final accent = entry.hasLiveSession
        ? scheme.primary
        : entry.isOnline
        ? kOnlineColor
        : scheme.outlineVariant;

    // The readable id is what the user of the tablet reads out over the
    // phone, so it stands on its own and can be selected and copied.
    final hardware = [
      [device.manufacturer, device.model].whereType<String>().join(' '),
      if (device.androidVersion != null) 'Android ${device.androidVersion}',
    ].where((part) => part.trim().isNotEmpty).join(' · ');

    final badge = isAssistanceKnown || entry.hasLiveSession
        ? DeviceAssistanceBadge(entry: entry)
        : null;
    final action = DeviceEntryActionButton.hasAction(entry)
        ? DeviceEntryActionButton(
            entry: entry,
            assigningRequestId: assigningRequestId,
            onViewAssistance: onViewAssistance,
          )
        : null;
    final note = deviceAssistanceNote(entry);
    final openDetail = onOpenDetail == null
        ? null
        : IconButton(
            key: ValueKey('device_open_detail_${device.id}'),
            tooltip: 'Ver ficha del dispositivo',
            onPressed: onOpenDetail,
            icon: const Icon(Icons.chevron_right),
          );

    final identity = Row(
      children: [
        _DeviceAvatar(isOnline: entry.isOnline, accent: accent),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      device.displayName,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (!device.isActive) ...[
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Dispositivo deshabilitado por un administrador',
                      child: Icon(Icons.block, size: 16, color: scheme.error),
                    ),
                  ],
                ],
              ),
              if (device.alias case final alias?) ...[
                const SizedBox(height: 2),
                DeviceAliasLabel(
                  alias,
                  key: ValueKey('device_alias_${device.id}'),
                  style: theme.textTheme.bodyMedium,
                ),
              ],
              const SizedBox(height: 2),
              Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SelectableText(
                    device.publicId,
                    key: ValueKey('device_public_id_${device.id}'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (hardware.isNotEmpty)
                    Text(
                      hardware,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              _PresenceHistoryLine(
                key: ValueKey('device_presence_history_${device.id}'),
                summary: devicePresenceSummary(calendar, device),
                details: devicePresenceDetails(calendar, device),
              ),
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    note,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    final status = Wrap(
      spacing: 12,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        PresenceIndicator(isOnline: entry.isOnline),
        ?badge,
      ],
    );

    final diagnostics = hasRowDiagnostics(device.diagnostics)
        ? DeviceDiagnosticsRowSummary(
            key: ValueKey('device_diagnostics_${device.id}'),
            diagnostics: device.diagnostics!,
            calendar: calendar,
            now: builtAt,
          )
        : null;

    return Semantics(
      container: true,
      label: _semanticLabel(builtAt),
      child: Container(
        key: ValueKey('device_board_tile_${device.id}'),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        // The coloured strip says at a glance: in assistance, online, offline.
        child: Stack(
          children: [
            InkWell(
              key: ValueKey('device_board_tile_tap_${device.id}'),
              onTap: onOpenDetail,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth < compactBreakpoint) {
                      // Without an action, the diagnostics share the line of
                      // the detail button instead of adding one below it.
                      final diagnosticsBesideDetail =
                          action == null &&
                          openDetail != null &&
                          diagnostics != null;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          identity,
                          const SizedBox(height: 10),
                          status,
                          if (action != null || openDetail != null) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                // The action takes the whole free line, not
                                // half of it beside a spacer: that broke
                                // "TOMAR SOLICITUD" over several lines at
                                // 420 px. Where even the line is too short,
                                // the button shrinks instead of wrapping.
                                if (action != null)
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: action,
                                      ),
                                    ),
                                  )
                                else if (diagnosticsBesideDetail)
                                  Expanded(child: diagnostics)
                                else
                                  const Spacer(),
                                ?openDetail,
                              ],
                            ),
                          ],
                          if (diagnostics != null &&
                              !diagnosticsBesideDetail) ...[
                            const SizedBox(height: 8),
                            diagnostics,
                          ],
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(flex: 5, child: identity),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 4,
                          child: diagnostics == null
                              ? status
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    status,
                                    const SizedBox(height: 6),
                                    diagnostics,
                                  ],
                                ),
                        ),
                        if (action != null) ...[
                          const SizedBox(width: 12),
                          action,
                        ],
                        if (openDetail != null) ...[
                          const SizedBox(width: 4),
                          openDetail,
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 4,
              child: ColoredBox(color: accent),
            ),
          ],
        ),
      ),
    );
  }

  String _semanticLabel(DateTime builtAt) {
    final device = entry.device;
    final presence = entry.isOnline ? 'conectado' : 'desconectado';
    final assistance = deviceAssistanceLabel(entry);
    final diagnostics = diagnosticsSemanticSummary(device.diagnostics, builtAt);
    return [
      device.displayName,
      if (device.alias case final alias?) 'Alias $alias',
      'ID ${device.publicId}',
      presence,
      devicePresenceSummary(calendar, device),
      ?assistance,
      ?diagnostics,
    ].join(', ');
  }
}

/// The presence timestamp of the row: small, muted, at most two lines.
class _PresenceHistoryLine extends StatelessWidget {
  const _PresenceHistoryLine({
    required this.summary,
    required this.details,
    super.key,
  });

  final String summary;

  /// Both timestamps, for the tooltip.
  final String details;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Tooltip(
      message: details,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.history, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceAvatar extends StatelessWidget {
  const _DeviceAvatar({required this.isOnline, required this.accent});

  final bool isOnline;
  final Color accent;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: accent.withValues(alpha: isOnline ? 0.14 : 0.25),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(
      Icons.tablet_android_outlined,
      size: 22,
      color: isOnline ? accent : Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}
