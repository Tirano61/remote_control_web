import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../error/failure.dart';
import '../widgets/console_dialog_parts.dart';
import '../widgets/console_feedback.dart';
import 'deletion_cubit.dart';

/// The dialog that confirms a deletion, around what it says about the thing.
///
/// What it offers follows [state], never a guess:
///
/// ```text
/// nothing sent, still listed, nothing applied   CANCELAR/CERRAR, [confirmLabel]
/// on its way                                    nothing can be pressed or closed
/// answer lost, list being read                  CERRAR; nothing is sent meanwhile
/// list unreadable after a lost answer           CERRAR, COMPROBAR DE NUEVO
/// deleted, revocation incomplete                CERRAR, REPETIR ELIMINACIÓN
/// it did not exist any more                     CERRAR
/// ```
///
/// [isBlocked]: the console already knows that the backend would refuse it, and
/// [children] say why.
class DeletionDialogFrame extends StatelessWidget {
  const DeletionDialogFrame({
    required this.keyPrefix,
    required this.title,
    required this.confirmLabel,
    required this.state,
    required this.children,
    this.isBlocked = false,
    super.key,
  });

  /// Of the keys of the buttons and of what the dialog says about the state.
  final String keyPrefix;
  final String title;
  final String confirmLabel;
  final DeletionState state;
  final List<Widget> children;
  final bool isBlocked;

  static const String repeatLabel = 'REPETIR ELIMINACIÓN';
  static const String checkLabel = 'COMPROBAR DE NUEVO';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cubit = context.read<DeletionCubit>();
    final status = _status(state);
    return PopScope(
      canPop: !state.isSending,
      child: ConsoleDialogFrame(
        icon: Icon(Icons.delete_forever_outlined, color: scheme.error),
        title: title,
        actions: [
          TextButton(
            key: Key('${keyPrefix}_cancel'),
            onPressed: state.isSending
                ? null
                : () => Navigator.of(context).pop(),
            child: Text(state is DeletionIdle ? 'CANCELAR' : 'CERRAR'),
          ),
          ?_primary(context, cubit, scheme),
        ],
        children: [
          ...children,
          if (status != null) ...[
            const SizedBox(height: 8),
            // Read out as soon as it appears: what is above stays as it was.
            Semantics(liveRegion: true, child: status),
          ],
        ],
      ),
    );
  }

  Widget? _primary(
    BuildContext context,
    DeletionCubit cubit,
    ColorScheme scheme,
  ) => switch (state) {
    DeletionChecking() || DeletionCheckFailed() => FilledButton.tonal(
      key: Key('${keyPrefix}_check'),
      onPressed: state is DeletionCheckFailed ? cubit.check : null,
      child: BusyLabel(label: checkLabel, isBusy: state is DeletionChecking),
    ),
    DeletionFailed(isGone: true) || DeletionDone() => null,
    DeletionFailed(failure: AuthFailure()) => null,
    _ => FilledButton(
      key: Key('${keyPrefix}_confirm'),
      style: FilledButton.styleFrom(
        backgroundColor: scheme.error,
        foregroundColor: scheme.onError,
      ),
      onPressed: state.canConfirm && !isBlocked ? cubit.confirm : null,
      child: BusyLabel(
        label: switch (state) {
          DeletionFailed(wasApplied: true) => repeatLabel,
          DeletionSending(isRepeat: true) => repeatLabel,
          _ => confirmLabel,
        },
        isBusy: state.isSending,
      ),
    ),
  };

  Widget? _status(DeletionState state) => switch (state) {
    DeletionFailed(:final failure, :final isGone) => ConsoleBanner(
      key: Key('${keyPrefix}_error'),
      message: isGone
          ? '${failure.message} El listado se actualizó.'
          : failure.message,
      isError: true,
    ),
    DeletionChecking(:final failure) => Column(
      key: Key('${keyPrefix}_checking'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleBanner(
          message:
              '${failure.message} No se sabe si se eliminó: se está '
              'comprobando en el listado, y no se envía nada más hasta '
              'saberlo.',
          isError: true,
        ),
        const SizedBox(height: 8),
        const LinearProgressIndicator(),
      ],
    ),
    DeletionStillListed(:final failure) => ConsoleBanner(
      key: Key('${keyPrefix}_still_listed'),
      message:
          '${failure.message} Sigue en el listado, así que no se eliminó. '
          'Puedes volver a intentarlo.',
      isError: true,
    ),
    DeletionCheckFailed(:final failure, :final checkFailure) => ConsoleBanner(
      key: Key('${keyPrefix}_check_failed'),
      message:
          '${failure.message} No se sabe si se eliminó, y el listado tampoco '
          'se pudo leer: ${checkFailure.message} Compruébalo de nuevo antes '
          'de volver a intentarlo.',
      isError: true,
    ),
    _ => null,
  };
}
