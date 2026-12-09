import 'package:flutter/material.dart';

import '../activity_summary.dart';

/// Colour used for "connected" across the console, the same as the presence
/// dot of [PresenceIndicator].
const Color kOnlineColor = Color(0xFF1B9E4B);

/// The four figures at the top of the console.
///
/// A figure that cannot be verified is a dash, never a guess. Every tile is a
/// shortcut to where that figure lives on the page.
class ActivitySummaryBar extends StatelessWidget {
  const ActivitySummaryBar({
    required this.summary,
    this.onOnlineTap,
    this.onOfflineTap,
    this.onPendingTap,
    this.onAssistanceTap,
    super.key,
  });

  final ActivitySummary summary;
  final VoidCallback? onOnlineTap;
  final VoidCallback? onOfflineTap;
  final VoidCallback? onPendingTap;
  final VoidCallback? onAssistanceTap;

  static const double _gap = 12;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final outdated = summary.devicesOutdated
        ? 'Puede estar desactualizado'
        : null;

    final tiles = [
      _SummaryTile(
        id: 'summary_online',
        label: 'Dispositivos conectados',
        value: summary.onlineDevices,
        icon: Icons.wifi_tethering,
        color: kOnlineColor,
        caption: outdated,
        onTap: onOnlineTap,
      ),
      _SummaryTile(
        id: 'summary_offline',
        label: 'Dispositivos desconectados',
        value: summary.offlineDevices,
        icon: Icons.wifi_tethering_off,
        color: scheme.onSurfaceVariant,
        caption: outdated,
        onTap: onOfflineTap,
      ),
      _SummaryTile(
        id: 'summary_pending',
        label: 'Solicitudes pendientes',
        value: summary.pendingRequests,
        icon: Icons.support_agent,
        color: scheme.tertiary,
        onTap: onPendingTap,
      ),
      _SummaryTile(
        id: 'summary_assistance',
        label: 'Tus asistencias activas',
        value: summary.ownLiveSessions,
        icon: Icons.screen_share_outlined,
        color: scheme.primary,
        // The backend only tells each technician about their own session.
        caption: 'Solo las tuyas',
        onTap: onAssistanceTap,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final perRow = width >= 880 ? 4 : (width >= 440 ? 2 : 1);
        final tileWidth = (width - _gap * (perRow - 1)) / perRow;

        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final tile in tiles) SizedBox(width: tileWidth, child: tile),
          ],
        );
      },
    );
  }
}

class _SummaryTile extends StatelessWidget {
  _SummaryTile({
    required this.id,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.caption,
    this.onTap,
  }) : super(key: Key(id));

  final String id;
  final String label;
  final int? value;
  final IconData icon;
  final Color color;
  final String? caption;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final valueText = value?.toString() ?? '—';

    return Semantics(
      button: onTap != null,
      label: value == null ? '$label: no disponible' : '$label: $value',
      excludeSemantics: true,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        valueText,
                        key: Key('${id}_value'),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                        ),
                      ),
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      if (caption != null)
                        Text(
                          caption!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant.withValues(
                              alpha: 0.8,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
