import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/format/elapsed_label.dart';
import '../../../../core/presentation/widgets/console_dialog_parts.dart';
import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../../core/presentation/widgets/copy_value_button.dart';
import '../../../../core/presentation/widgets/presence_indicator.dart';
import '../../../auth/presentation/widgets/session_dialog.dart';
import '../../../devices/domain/entities/device.dart';
import '../../../devices/presentation/bloc/devices/devices_bloc.dart';
import '../../domain/services/device_enrollment_evidence.dart';
import '../bloc/enrollment_code/enrollment_code_cubit.dart';
import 'dialog_device_identity.dart';

/// Issues the activation code of [device] and shows it, once.
///
/// Opening it asks for nothing: it first says what the code is for and what it
/// will replace. The code lives in the [EnrollmentCodeCubit] above this dialog,
/// so closing it — or the session ending — is enough to forget it.
///
/// Enrolling and re-enrolling are the same endpoint and the same dialog; only
/// the consequences differ, and they are worded from what `GET /devices` shows.
class EnrollmentCodeDialog extends StatelessWidget {
  const EnrollmentCodeDialog({
    required this.device,
    required this.hasOwnAssistance,
    super.key,
  });

  final Device device;

  /// The signed-in user has a live assistance on this device.
  final bool hasOwnAssistance;

  @override
  Widget build(BuildContext context) {
    return BlocListener<DevicesBloc, DevicesState>(
      // Only what a read just answered. A reload that starts emits again the list
      // there was, which may be older than the code: the device was enabled by
      // somebody else since, or the backend would not have issued it.
      listenWhen: (previous, current) =>
          current is DevicesLoaded &&
          !(previous is DevicesLoaded &&
              identical(previous.devices, current.devices)),
      listener: (context, state) {
        final isDisabled =
            state is DevicesLoaded &&
            state.devices.any(
              (listed) => listed.id == device.id && !listed.isActive,
            );
        if (isDisabled) context.read<EnrollmentCodeCubit>().deviceDisabled();
      },
      child: _buildDialog(),
    );
  }

  Widget _buildDialog() {
    final isReEnrollment = device.wasSeenActivated;
    return BlocConsumer<EnrollmentCodeCubit, EnrollmentCodeState>(
      listenWhen: (_, current) => current is EnrollmentCodeFailed,
      listener: (context, state) {
        if (state case EnrollmentCodeFailed(:final failure)) {
          handleSessionFailure(context, failure);
        }
      },
      builder: (context, state) {
        final isIssuing = state is EnrollmentCodeIssuing;
        final canIssue = state is! EnrollmentCodeAvailable;
        return ConsoleDialogFrame(
          key: const Key('enrollment_code_dialog'),
          title: switch (state) {
            EnrollmentCodeAvailable() => 'Activar dispositivo',
            _ when isReEnrollment => 'Re-enrolar dispositivo',
            _ => 'Generar código de activación',
          },
          actions: [
            TextButton(
              key: const Key('enrollment_code_close'),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                state is EnrollmentCodeNotRequested ? 'CANCELAR' : 'CERRAR',
              ),
            ),
            if (canIssue)
              FilledButton(
                key: const Key('enrollment_code_issue'),
                onPressed: isIssuing
                    ? null
                    : () => context.read<EnrollmentCodeCubit>().issue(),
                child: BusyLabel(
                  label: state is EnrollmentCodeNotRequested
                      ? 'GENERAR CÓDIGO'
                      : 'GENERAR OTRO CÓDIGO',
                  isBusy: isIssuing,
                ),
              ),
          ],
          children: [
            DialogDeviceIdentity(device: device),
            const SizedBox(height: 16),
            ...switch (state) {
              EnrollmentCodeNotRequested() ||
              EnrollmentCodeIssuing() => _consequences(isReEnrollment),
              EnrollmentCodeAvailable() => [
                _AvailableCode(state: state, device: device),
              ],
              EnrollmentCodeExpired() => const [
                ConsoleBanner(
                  key: Key('enrollment_code_expired'),
                  message:
                      'El código venció y ya no sirve. Genera otro para activar '
                      'la tablet.',
                  isError: true,
                ),
              ],
              EnrollmentCodeInvalidated() => const [
                ConsoleBanner(
                  key: Key('enrollment_code_device_disabled'),
                  message:
                      'El dispositivo fue deshabilitado y el servidor invalidó '
                      'el código: ya no sirve, tampoco si se vuelve a '
                      'habilitar. Habilítalo y genera otro.',
                  isError: true,
                ),
              ],
              EnrollmentCodeFailed(:final failure, :final isOutcomeUnknown) => [
                ConsoleBanner(
                  key: const Key('enrollment_code_error'),
                  message: isOutcomeUnknown
                      ? '${failure.message} Si el servidor llegó a generar un '
                            'código, no se puede recuperar: genera otro y el '
                            'anterior deja de servir.'
                      : failure.message,
                  isError: true,
                ),
              ],
            },
          ],
        );
      },
    );
  }

  List<Widget> _consequences(bool isReEnrollment) => [
    if (hasOwnAssistance) ...[
      const DialogWarning(
        key: Key('enrollment_code_own_assistance'),
        message:
            'Tienes una asistencia en curso con este dispositivo: terminará '
            'cuando una tablet use el código.',
      ),
      const SizedBox(height: 16),
    ],
    ConsequenceList(
      key: Key(
        isReEnrollment
            ? 'enrollment_code_re_enrollment_note'
            : 'enrollment_code_first_note',
      ),
      items: [
        'El código es temporal y de un solo uso. Se muestra una sola vez.',
        'Los códigos pendientes de este dispositivo dejan de servir al generar '
            'otro.',
        if (isReEnrollment) ...[
          'Generarlo no interrumpe nada. Cuando una tablet lo use, el servidor '
              'revoca la credencial anterior, corta sus conexiones y finaliza '
              'la asistencia que esté abierta, tuya o de otro técnico.',
          'En una tablet ya activada, el formulario aparece al reinstalar la '
              'aplicación o borrar sus datos, o con «Activar de nuevo» cuando '
              'el servidor rechazó su credencial.',
        ] else
          'Si alguna tablet ya estaba activada con este identificador, su '
              'credencial deja de valer cuando se use el código.',
      ],
    ),
  ];
}

class _AvailableCode extends StatelessWidget {
  const _AvailableCode({required this.state, required this.device});

  final EnrollmentCodeAvailable state;
  final Device device;

  static String _twoDigits(int value) => value.toString().padLeft(2, '0');

  static String _clock(Duration left) =>
      '${_twoDigits(left.inMinutes)}:${_twoDigits(left.inSeconds % 60)}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = state.code;
    final digits = code.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DialogValueBox(
          label: 'Identificador del dispositivo',
          value: code.publicId,
          valueKey: const Key('enrollment_code_public_id'),
          copy: CopyValueButton(
            key: const Key('enrollment_code_copy_public_id'),
            value: code.publicId,
            what: 'el identificador',
          ),
        ),
        const SizedBox(height: 12),
        DialogValueBox(
          label: 'Código de activación',
          // Grouped to be read out; what is copied has no space.
          value: '${digits.substring(0, 3)} ${digits.substring(3)}',
          valueKey: const Key('enrollment_code_value'),
          isProminent: true,
          copy: CopyValueButton(
            key: const Key('enrollment_code_copy_value'),
            value: digits,
            what: 'el código',
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Código temporal de un solo uso. Vence el '
          '${shortTimestamp(code.expiresAt)} · quedan '
          '${_clock(state.remaining)}',
          key: const Key('enrollment_code_expiry'),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 16),
        const ConsequenceList(
          items: [
            'Abre la aplicación Asistencia remota en la tablet.',
            'En «Activar dispositivo», ingresa el identificador y el código, y '
                'pulsa «Activar».',
            'Si cierras esta ventana, el código no se puede volver a ver.',
            'Puede dejar de servir antes de vencer: si se genera otro o se '
                'deshabilita el dispositivo. Lo que haga otro administrador '
                'puede no verse aquí; si la tablet lo rechaza, genera otro.',
          ],
        ),
        const SizedBox(height: 4),
        // The backend announces no use of a code. What can be seen is the
        // tablet connecting, through the list the console already re-reads.
        BlocBuilder<DevicesBloc, DevicesState>(
          builder: (context, devices) {
            final listed = devices is DevicesLoaded
                ? devices.devices.where((item) => item.id == device.id)
                : const <Device>[];
            final current = listed.isEmpty ? device : listed.first;
            return Wrap(
              key: const Key('enrollment_code_presence'),
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Dispositivo:'),
                PresenceIndicator(isOnline: current.isOnline),
              ],
            );
          },
        ),
      ],
    );
  }
}
