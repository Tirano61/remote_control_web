import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../features/remote_session/presentation/widgets/start_assistance_button.dart';
import '../../../../features/support/presentation/bloc/support_requests/support_requests_bloc.dart';
import '../device_board_entry.dart';

/// Pieces of a [DeviceBoardEntry] shared by the board row and the device
/// detail, so both always say the same thing and offer the same action: there
/// is one source of the assistance state — [DeviceBoardEntry.assistance] — and
/// one place that turns it into words and buttons.

/// Short label of the assistance, `null` when there is none.
///
/// "EN ASISTENCIA" is reserved for the technician's own session once the
/// backend confirmed it `ACTIVE`. A request held by someone else is not called
/// an assistance: the backend does not expose other technicians' sessions, and
/// `ACCEPTED` does not imply one exists.
String? deviceAssistanceLabel(DeviceBoardEntry entry) =>
    switch (entry.assistance) {
      DeviceAssistance.none => null,
      DeviceAssistance.waiting => 'SOLICITA ASISTENCIA',
      DeviceAssistance.assignedToMe => 'ESPERANDO AL USUARIO',
      DeviceAssistance.acceptedByMe => 'AUTORIZADA',
      DeviceAssistance.withOtherTechnician => 'CON OTRO TÉCNICO',
      DeviceAssistance.connecting => 'CONECTANDO',
      DeviceAssistance.inAssistance => 'EN ASISTENCIA',
      DeviceAssistance.unverified => 'SIN CONFIRMAR',
    };

/// One line explaining the state when the label alone is not enough.
String? deviceAssistanceNote(DeviceBoardEntry entry) =>
    switch (entry.assistance) {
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

/// Chip with the assistance state of the device.
class DeviceAssistanceBadge extends StatelessWidget {
  const DeviceAssistanceBadge({
    required this.entry,
    this.keyPrefix = 'device_assistance_badge_',
    super.key,
  });

  final DeviceBoardEntry entry;

  /// Prefix of the chip's key, so the board and the detail stay addressable
  /// separately.
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final label = deviceAssistanceLabel(entry);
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
      key: ValueKey('$keyPrefix${entry.id}'),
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

/// The single action available for the device, or nothing.
///
/// Every one of them is an existing flow, dispatched to the BLoC that owns it:
/// the assignment to [SupportRequestsBloc], the start of an assistance through
/// [StartAssistanceButton] — which only exists for a request the tablet
/// `ACCEPTED` — and "view" to whoever shows the assistance. Nothing here can
/// start an assistance the user did not authorize, nor reach a `CLOSED` one.
class DeviceEntryActionButton extends StatelessWidget {
  const DeviceEntryActionButton({
    required this.entry,
    required this.assigningRequestId,
    required this.onViewAssistance,
    this.keyPrefix = 'board_',
    super.key,
  });

  final DeviceBoardEntry entry;

  /// The `assign` in flight anywhere on the console, if any.
  final String? assigningRequestId;

  final VoidCallback onViewAssistance;

  /// Prefix of the button keys: `board_` on the board, `detail_` in the
  /// device detail.
  final String keyPrefix;

  /// Whether [entry] offers any action at all.
  static bool hasAction(DeviceBoardEntry entry) =>
      entry.action != DeviceBoardAction.none &&
      (entry.action == DeviceBoardAction.viewAssistance ||
          entry.request != null);

  @override
  Widget build(BuildContext context) {
    final request = entry.request;
    switch (entry.action) {
      case DeviceBoardAction.none:
        return const SizedBox.shrink();
      case DeviceBoardAction.viewAssistance:
        return OutlinedButton.icon(
          key: ValueKey('${keyPrefix}view_assistance_${entry.id}'),
          onPressed: onViewAssistance,
          icon: const Icon(Icons.visibility_outlined, size: 18),
          label: const Text('VER ASISTENCIA'),
        );
      case DeviceBoardAction.startAssistance:
        if (request == null) return const SizedBox.shrink();
        return StartAssistanceButton(
          supportRequestId: request.id,
          keyPrefix: '${keyPrefix}start_assistance_',
          padding: EdgeInsets.zero,
        );
      case DeviceBoardAction.takeRequest:
        if (request == null) return const SizedBox.shrink();
        final isAssigning = assigningRequestId == request.id;
        final canPress = entry.canTakeRequest && assigningRequestId == null;
        return FilledButton.icon(
          key: ValueKey('${keyPrefix}assign_button_${request.id}'),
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
}
