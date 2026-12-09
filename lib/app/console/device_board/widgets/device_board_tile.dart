import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/widgets/presence_indicator.dart';
import '../../../../features/remote_session/presentation/widgets/start_assistance_button.dart';
import '../../../../features/support/presentation/bloc/support_requests/support_requests_bloc.dart';
import '../device_board_entry.dart';
import 'activity_summary_bar.dart';

/// One device of the board.
///
/// Presence comes from `GET /devices` only. The action is one of the flows the
/// console already had — take the request, start the assistance the tablet
/// accepted, look at the open assistance — dispatched to the BLoC that owns
/// it; nothing here can start an assistance the user did not authorise.
class DeviceBoardTile extends StatelessWidget {
  const DeviceBoardTile({
    required this.entry,
    required this.isAssistanceKnown,
    required this.assigningRequestId,
    required this.onViewAssistance,
    super.key,
  });

  final DeviceBoardEntry entry;

  /// Whether the support queue was read; otherwise the assistance badge is
  /// left out rather than guessed.
  final bool isAssistanceKnown;

  /// The `assign` in flight anywhere on the console, if any.
  final String? assigningRequestId;

  final VoidCallback onViewAssistance;

  /// Below this width the row stacks its parts instead of lining them up.
  static const double compactBreakpoint = 620;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final device = entry.device;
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
        ? _AssistanceBadge(entry: entry)
        : null;
    final action = _action(context);
    final note = _note();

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

    return Semantics(
      container: true,
      label: _semanticLabel(),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < compactBreakpoint) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        identity,
                        const SizedBox(height: 10),
                        status,
                        if (action != null) ...[
                          const SizedBox(height: 10),
                          action,
                        ],
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(flex: 5, child: identity),
                      const SizedBox(width: 12),
                      Expanded(flex: 4, child: status),
                      if (action != null) ...[
                        const SizedBox(width: 12),
                        action,
                      ],
                    ],
                  );
                },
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

  Widget? _action(BuildContext context) {
    final request = entry.request;
    switch (entry.action) {
      case DeviceBoardAction.none:
        return null;
      case DeviceBoardAction.viewAssistance:
        return OutlinedButton.icon(
          key: ValueKey('board_view_assistance_${entry.id}'),
          onPressed: onViewAssistance,
          icon: const Icon(Icons.visibility_outlined, size: 18),
          label: const Text('VER ASISTENCIA'),
        );
      case DeviceBoardAction.startAssistance:
        if (request == null) return null;
        return StartAssistanceButton(
          supportRequestId: request.id,
          keyPrefix: 'board_start_assistance_',
          padding: EdgeInsets.zero,
        );
      case DeviceBoardAction.takeRequest:
        if (request == null) return null;
        final isAssigning = assigningRequestId == request.id;
        final canPress = entry.canTakeRequest && assigningRequestId == null;
        return FilledButton.icon(
          key: ValueKey('board_assign_button_${request.id}'),
          onPressed: canPress
              ? () => context.read<SupportRequestsBloc>().add(
                  SupportRequestAssignRequested(request.id),
                )
              : null,
          icon: isAssigning
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.support_agent, size: 18),
          label: const Text('TOMAR SOLICITUD'),
        );
    }
  }

  String? _note() => switch (entry.assistance) {
    DeviceAssistance.waiting when !entry.isOnline =>
      'Desconectado: la solicitud no puede tomarse hasta que vuelva.',
    DeviceAssistance.assignedToMe =>
      'Esperando que el usuario acepte en la tablet.',
    DeviceAssistance.acceptedByMe when entry.blockedByOwnSession =>
      'Finaliza tu asistencia actual para iniciar esta.',
    DeviceAssistance.withOtherTechnician =>
      'Atendida por ${entry.request?.technician?.name ?? 'otro técnico'}.',
    DeviceAssistance.unverified =>
      'No se pudo confirmar la asistencia con el servidor.',
    _ => null,
  };

  String _semanticLabel() {
    final device = entry.device;
    final presence = entry.isOnline ? 'conectado' : 'desconectado';
    final assistance = _AssistanceBadge.labelOf(entry);
    return [
      device.displayName,
      'ID ${device.publicId}',
      presence,
      ?assistance,
    ].join(', ');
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

/// What the console knows about the assistance of the device.
///
/// "EN ASISTENCIA" is reserved for the technician's own session once the
/// backend confirmed it `ACTIVE`. A request held by someone else is not called
/// an assistance: the backend does not expose other technicians' sessions, and
/// `ACCEPTED` does not imply one exists.
class _AssistanceBadge extends StatelessWidget {
  const _AssistanceBadge({required this.entry});

  final DeviceBoardEntry entry;

  static String? labelOf(DeviceBoardEntry entry) => switch (entry.assistance) {
    DeviceAssistance.none => null,
    DeviceAssistance.waiting => 'SOLICITA ASISTENCIA',
    DeviceAssistance.assignedToMe => 'ESPERANDO AL USUARIO',
    DeviceAssistance.acceptedByMe => 'AUTORIZADA',
    DeviceAssistance.withOtherTechnician => 'CON OTRO TÉCNICO',
    DeviceAssistance.connecting => 'CONECTANDO',
    DeviceAssistance.inAssistance => 'EN ASISTENCIA',
    DeviceAssistance.unverified => 'SIN CONFIRMAR',
  };

  @override
  Widget build(BuildContext context) {
    final label = labelOf(entry);
    if (label == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (background, foreground, icon) = switch (entry.assistance) {
      DeviceAssistance.inAssistance => (
        scheme.primary,
        scheme.onPrimary,
        Icons.screen_share,
      ),
      DeviceAssistance.connecting => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
        Icons.sync,
      ),
      DeviceAssistance.unverified => (
        scheme.errorContainer,
        scheme.onErrorContainer,
        Icons.help_outline,
      ),
      DeviceAssistance.waiting => (
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
        Icons.front_hand_outlined,
      ),
      DeviceAssistance.acceptedByMe => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
        Icons.verified_user_outlined,
      ),
      _ => (
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
        Icons.schedule,
      ),
    };

    return Container(
      key: ValueKey('device_assistance_badge_${entry.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
