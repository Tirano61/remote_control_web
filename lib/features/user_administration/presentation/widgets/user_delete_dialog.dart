import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/deletion/deletion_cubit.dart';
import '../../../../core/presentation/deletion/deletion_dialog_frame.dart';
import '../../../../core/presentation/widgets/console_dialog_parts.dart';
import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../../auth/presentation/widgets/session_dialog.dart';
import '../../domain/entities/administered_user.dart';

/// Confirms deleting the account of [user] for good, and says what it really
/// does.
///
/// Every sentence is a documented effect of `DELETE /auth/users/:id`, carried out
/// by the backend before it answers. Never opened for the administrator's own
/// account: the backend refuses it, and the console does not offer it.
class UserDeleteDialog extends StatelessWidget {
  const UserDeleteDialog({required this.user, super.key});

  final AdministeredUser user;

  static const String confirmLabel = 'ELIMINAR USUARIO';

  static const String lossOfAccess =
      'Pierde el acceso para siempre: no puede volver a iniciar sesión con esta '
      'cuenta, y las sesiones que tenga abiertas dejan de valer en el momento.';

  static const List<String> consequences = [
    'El servidor corta sus conexiones. Si está atendiendo una asistencia, el '
        'sistema la finaliza; las solicitudes que tenía asignadas y sin '
        'asistencia se cancelan.',
    'No se puede deshacer: la cuenta no se puede reactivar ni recuperar.',
    'Su historial se conserva: las asistencias que atendió siguen en '
        'HISTORIAL, con su nombre.',
    'Su correo queda libre: se puede crear con él una cuenta nueva, que no '
        'hereda nada de esta.',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
        key: const Key('user_delete_dialog'),
        keyPrefix: 'user_delete',
        title: '¿Eliminar la cuenta?',
        confirmLabel: confirmLabel,
        state: state,
        children: [
          Text(
            user.fullName,
            key: const Key('user_delete_name'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            user.email,
            key: const Key('user_delete_email'),
            style: theme.textTheme.bodyLarge,
          ),
          Text(
            user.isActive
                ? user.roles.displayLabel
                : '${user.roles.displayLabel} · Cuenta inactiva',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          const DialogWarning(
            key: Key('user_delete_loss_of_access'),
            message: lossOfAccess,
          ),
          const SizedBox(height: 16),
          if (user.roles.has(UserRole.admin)) ...[
            const ConsoleBanner(
              key: Key('user_delete_administrator_note'),
              message:
                  'Es una cuenta de administrador: también deja de poder '
                  'administrar dispositivos y usuarios. El servidor conserva '
                  'siempre al menos un administrador activo, y nunca elimina '
                  'la cuenta con la que se pide.',
              isError: false,
            ),
            const SizedBox(height: 16),
          ],
          const ConsequenceList(items: consequences),
          Text(
            user.isActive
                ? '¿Sólo hay que suspenderla un tiempo? Usa DESACTIVAR: se '
                      'puede reactivar.'
                : 'Ya está desactivada: no puede iniciar sesión. Eliminarla es '
                      'para que deje de existir.',
            key: const Key('user_delete_alternatives'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
