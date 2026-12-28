import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/deletion/deletion_cubit.dart';
import '../../../../core/presentation/deletion/deletion_dialog_frame.dart';
import '../../../../core/presentation/widgets/console_dialog_parts.dart';
import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../auth/presentation/widgets/session_dialog.dart';
import '../../../devices/domain/entities/device.dart';
import '../../../devices/presentation/widgets/device_alias_label.dart';

/// Confirms deleting [device] for good, and says what it really does.
///
/// Every sentence is a documented effect of `DELETE /devices/:id`, carried out by
/// the backend before it answers. The dialog closes with how the deletion is
/// known to be done; until then it says why it is not.
class DeviceDeleteDialog extends StatelessWidget {
  const DeviceDeleteDialog({
    required this.device,
    required this.hasOwnAssistance,
    required this.hasRequestOfAnotherTechnician,
    super.key,
  });

  final Device device;

  /// The signed-in user has a live assistance on this device: the backend
  /// refuses the deletion (`409 DEVICE_ACTIVE_ASSISTANCE`), so it is not sent.
  final bool hasOwnAssistance;

  /// Another technician holds a support request of this device. Whether their
  /// assistance started is not visible here: the backend does not expose it.
  final bool hasRequestOfAnotherTechnician;

  static const String confirmLabel = 'ELIMINAR DISPOSITIVO';

  static const List<String> consequences = [
    'La tablet se desconecta en el momento. Su credencial y sus códigos de '
        'activación pendientes dejan de servir para siempre: no vuelve a '
        'conectarse como esta balanza.',
    'Sus solicitudes de asistencia abiertas se cancelan.',
    'Deja de aparecer en el panel y en la administración. Su identificador no '
        'se asigna nunca a otro dispositivo.',
    'Su historial se conserva: sus asistencias siguen en HISTORIAL, con su '
        'nombre y su identificador.',
    'La tablet se puede activar después en otro dispositivo, con un código '
        'nuevo.',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BlocConsumer<DeletionCubit, DeletionState>(
      listener: (context, state) => switch (state) {
        DeletionFailed(:final failure) => handleSessionFailure(
          context,
          failure,
        ),
        DeletionCheckFailed(:final checkFailure) => handleSessionFailure(
          context,
          checkFailure,
        ),
        DeletionDone(:final proof) => Navigator.of(context).pop(proof),
        _ => null,
      },
      builder: (context, state) => DeletionDialogFrame(
        key: const Key('device_delete_dialog'),
        keyPrefix: 'device_delete',
        title: '¿Eliminar el dispositivo?',
        confirmLabel: confirmLabel,
        state: state,
        isBlocked: hasOwnAssistance,
        children: [
          Text(
            device.name?.trim().isNotEmpty == true
                ? device.name!.trim()
                : 'Sin nombre',
            key: const Key('device_delete_name'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (device.alias case final alias?)
            DeviceAliasLabel(alias, key: const Key('device_delete_alias')),
          Text(
            'Identificador: ${device.publicId}',
            key: const Key('device_delete_public_id'),
            style: theme.textTheme.bodyLarge?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 16),
          const DialogWarning(
            key: Key('device_delete_final_warning'),
            message:
                'Es definitivo: un dispositivo eliminado no se puede '
                'restaurar, habilitar ni re-enrolar.',
          ),
          const SizedBox(height: 16),
          if (hasOwnAssistance) ...[
            const DialogWarning(
              key: Key('device_delete_own_assistance'),
              message:
                  'Tienes una asistencia en curso con este dispositivo, y el '
                  'servidor no elimina un dispositivo mientras tiene una. '
                  'Finalízala primero.',
            ),
            const SizedBox(height: 16),
          ] else if (hasRequestOfAnotherTechnician) ...[
            const ConsoleBanner(
              key: Key('device_delete_other_technician'),
              message:
                  'Otro técnico tiene una solicitud de este dispositivo. Si su '
                  'asistencia ya empezó, el servidor no lo eliminará hasta que '
                  'termine; si todavía no empezó, la solicitud se cancela.',
              isError: false,
            ),
            const SizedBox(height: 16),
          ],
          const ConsequenceList(items: consequences),
          Text(
            '¿Sólo hay que dejarla fuera de servicio un tiempo? Usa '
            'DESHABILITAR. ¿Se reinstaló la aplicación o se cambió la tablet? '
            'Usa RE-ENROLAR: conserva el dispositivo y su historial.',
            key: const Key('device_delete_alternatives'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
