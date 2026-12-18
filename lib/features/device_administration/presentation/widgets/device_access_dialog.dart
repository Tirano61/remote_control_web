import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/widgets/console_dialog_parts.dart';
import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../auth/presentation/widgets/session_dialog.dart';
import '../../../devices/domain/entities/device.dart';
import '../bloc/device_change/device_change_cubit.dart';
import 'dialog_device_identity.dart';

/// Confirms enabling or disabling [device], and says what it really does.
///
/// Every sentence is a documented effect of `PATCH /devices/:id`: the backend
/// carries them out, all or none, before it answers. The dialog closes with the
/// device once it is done.
class DeviceAccessDialog extends StatelessWidget {
  const DeviceAccessDialog({
    required this.device,
    required this.enable,
    required this.hasOwnAssistance,
    super.key,
  });

  final Device device;
  final bool enable;

  /// The signed-in user has a live assistance on this device. Nobody else's can
  /// be known: the backend does not expose them.
  final bool hasOwnAssistance;

  static const List<String> _disabling = [
    'La tablet se desconecta en el momento y no puede volver a autenticarse ni '
        'pedir asistencia mientras siga deshabilitada.',
    'Si hay una asistencia abierta con este dispositivo, tuya o de otro '
        'técnico, el servidor la finaliza.',
    'Los códigos de activación pendientes dejan de servir para siempre.',
    'No se borra nada: conserva su historial y su credencial. Se puede '
        'habilitar de nuevo.',
  ];

  static const List<String> _enabling = [
    'El servidor vuelve a aceptar la credencial que el dispositivo tenga '
        'vigente. Si nunca se activó, o si la tablet ya no la conserva, hace '
        'falta un código de activación.',
    'Los códigos generados antes de deshabilitarlo no vuelven a servir: hay que '
        'generar otro.',
    'Si la tablet quedó en «Autenticación rechazada», no se reconecta sola: '
        'hay que pulsar «Reintentar» en ella.',
    'Las asistencias anteriores siguen finalizadas: una nueva necesita otra '
        'solicitud y la autorización del usuario.',
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return BlocConsumer<DeviceChangeCubit, DeviceChangeState>(
      listener: (context, state) {
        if (state case DeviceChangeFailed(:final failure)) {
          handleSessionFailure(context, failure);
        }
        if (state case DeviceChangeSaved(:final device)) {
          Navigator.of(context).pop(device);
        }
      },
      builder: (context, state) {
        final isSaving = state.isSaving;
        return PopScope(
          canPop: !isSaving,
          child: ConsoleDialogFrame(
            key: Key(enable ? 'device_enable_dialog' : 'device_disable_dialog'),
            icon: Icon(
              enable ? Icons.check_circle_outline : Icons.block,
              color: enable ? null : scheme.error,
            ),
            title: enable
                ? '¿Habilitar el dispositivo?'
                : '¿Deshabilitar el dispositivo?',
            actions: [
              TextButton(
                key: const Key('device_access_cancel'),
                onPressed: isSaving ? null : () => Navigator.of(context).pop(),
                child: const Text('CANCELAR'),
              ),
              FilledButton(
                key: const Key('device_access_confirm'),
                style: enable
                    ? null
                    : FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                      ),
                onPressed: isSaving
                    ? null
                    : () => context.read<DeviceChangeCubit>().setEnabled(
                        device,
                        enabled: enable,
                      ),
                child: BusyLabel(
                  label: enable ? 'HABILITAR' : 'DESHABILITAR',
                  isBusy: isSaving,
                ),
              ),
            ],
            children: [
              DialogDeviceIdentity(device: device),
              const SizedBox(height: 16),
              if (!enable && hasOwnAssistance) ...[
                const DialogWarning(
                  key: Key('device_access_own_assistance'),
                  message:
                      'Tienes una asistencia en curso con este dispositivo: '
                      'terminará ahora.',
                ),
                const SizedBox(height: 16),
              ],
              ConsequenceList(items: enable ? _enabling : _disabling),
              if (state case DeviceChangeFailed(
                :final failure,
                :final isOutcomeUnknown,
              )) ...[
                const SizedBox(height: 8),
                ConsoleBanner(
                  key: const Key('device_access_error'),
                  message: isOutcomeUnknown
                      ? '${failure.message} No se sabe si el cambio se aplicó; '
                            'repetirlo es seguro.'
                      : failure.message,
                  isError: true,
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
