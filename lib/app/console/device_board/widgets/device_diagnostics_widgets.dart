import 'package:flutter/material.dart';

import '../../../../features/devices/domain/entities/device_diagnostics.dart';
import '../../../../features/remote_session_history/domain/time/local_calendar.dart';
import '../device_diagnostics_presentation.dart';
import 'activity_summary_bar.dart';

/// Amber of an intermediate battery: readable on the light surface.
const Color kIntermediateBatteryColor = Color(0xFFB26A00);

/// A battery icon that fills in proportion to [level], coloured by its band.
///
/// The colour is a second signal only: the bars and the percentage that goes
/// with it carry the level on their own.
class BatteryLevelIcon extends StatelessWidget {
  const BatteryLevelIcon({required this.level, this.size = 16, super.key});

  /// 0–100, or `null` when unknown.
  final int? level;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final value = level;
    if (value == null) {
      return Icon(
        Icons.battery_unknown,
        size: size,
        color: scheme.onSurfaceVariant,
      );
    }
    return Icon(
      _icons[batteryBars(value)],
      size: size,
      color: batteryLevelColor(scheme, BatteryLevelBand.of(value)!),
    );
  }

  static const List<IconData> _icons = [
    Icons.battery_0_bar,
    Icons.battery_1_bar,
    Icons.battery_2_bar,
    Icons.battery_3_bar,
    Icons.battery_4_bar,
    Icons.battery_5_bar,
    Icons.battery_full,
  ];
}

/// Colour of a battery band: low in the error colour, intermediate in amber,
/// sufficient in the online green.
Color batteryLevelColor(ColorScheme scheme, BatteryLevelBand band) =>
    switch (band) {
      BatteryLevelBand.low => scheme.error,
      BatteryLevelBand.intermediate => kIntermediateBatteryColor,
      BatteryLevelBand.sufficient => kOnlineColor,
    };

/// The diagnostics of one board row: battery, charging state and installed
/// version — only the values the backend has — plus a warning when the
/// report is not recent.
///
/// Small and muted, one line when there is room; it wraps instead of
/// overflowing. Its tooltip gives every value and the report date. It
/// describes the tablet and nothing else: it neither shows nor implies
/// presence, and it enables no action.
class DeviceDiagnosticsRowSummary extends StatelessWidget {
  const DeviceDiagnosticsRowSummary({
    required this.diagnostics,
    required this.calendar,
    required this.now,
    super.key,
  });

  final DeviceDiagnostics diagnostics;
  final LocalCalendar calendar;

  /// When the row was built: the age of the report is measured against it.
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final textStyle = theme.textTheme.bodySmall?.copyWith(color: muted);
    final level = diagnostics.batteryLevel;
    final isCharging = diagnostics.isCharging;
    final version = installedVersionLabel(diagnostics);
    final freshness = DiagnosticsFreshness.of(diagnostics.reportedAt, now);
    final warning = freshness.shortLabel;

    Widget item(String key, Widget? icon, String text, {TextStyle? style}) =>
        Row(
          key: ValueKey('device_diagnostics_${key}_text'),
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[icon, const SizedBox(width: 3)],
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style ?? textStyle,
              ),
            ),
          ],
        );

    return Tooltip(
      message: diagnosticsRowTooltip(calendar, diagnostics, now),
      child: Wrap(
        spacing: 12,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (level != null)
            item(
              'battery',
              BatteryLevelIcon(level: level, size: 15),
              batteryLevelLabel(level),
              style: textStyle?.copyWith(
                fontWeight: FontWeight.w600,
                color: BatteryLevelBand.of(level) == BatteryLevelBand.low
                    ? theme.colorScheme.error
                    : null,
              ),
            ),
          if (isCharging != null)
            item(
              'charging',
              isCharging ? Icon(Icons.bolt, size: 15, color: muted) : null,
              chargingLabel(isCharging),
            ),
          if (version != null)
            item(
              'version',
              Icon(Icons.apps, size: 14, color: muted),
              'App $version',
            ),
          if (warning != null)
            item(
              'age',
              Icon(
                freshness == DiagnosticsFreshness.old
                    ? Icons.warning_amber_rounded
                    : Icons.schedule,
                size: 14,
                color: muted,
              ),
              warning,
              style: textStyle?.copyWith(fontStyle: FontStyle.italic),
            ),
        ],
      ),
    );
  }
}
