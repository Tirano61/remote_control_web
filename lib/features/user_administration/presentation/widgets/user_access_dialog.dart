import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/widgets/console_dialog_parts.dart';
import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../../auth/presentation/widgets/session_dialog.dart';
import '../../domain/entities/administered_user.dart';
import '../bloc/user_change/user_change_cubit.dart';

/// Confirms activating or deactivating [user], and says what it really does.
///
/// Every sentence is a documented effect of `PATCH /auth/users/:id`, carried out
/// by the backend before it answers. The dialog closes with the account once it
/// is done.
class UserAccessDialog extends StatelessWidget {
  const UserAccessDialog({
    required this.user,
    required this.activate,
    super.key,
  });

  final AdministeredUser user;
  final bool activate;

  static const List<String> _deactivating = [
    'Pierde el acceso en el momento: no puede iniciar sesión, y las sesiones '
        'que tenga abiertas dejan de valer.',
    'El servidor revoca todas sus conexiones.',
    'Si está atendiendo una asistencia, el sistema la finaliza.',
    'No se borra nada: conserva su historial, y la cuenta se puede reactivar.',
  ];

  static const List<String> _activating = [
    'Vuelve a tener acceso, con el correo y la contraseña de siempre. Tiene que '
        'iniciar sesión de nuevo.',
    'Las sesiones que tenía antes de la desactivación siguen sin valer: no se '
        'recupera ninguna.',
    'Las asistencias que se finalizaron siguen finalizadas.',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return BlocConsumer<UserChangeCubit, UserChangeState>(
      listener: (context, state) {
        if (state case UserChangeFailed(:final failure)) {
          handleSessionFailure(context, failure);
        }
        if (state case UserChangeSaved(:final user)) {
          Navigator.of(context).pop(user);
        }
      },
      builder: (context, state) {
        final isSaving = state.isSaving;
        return PopScope(
          canPop: !isSaving,
          child: ConsoleDialogFrame(
            key: Key(
              activate ? 'user_activate_dialog' : 'user_deactivate_dialog',
            ),
            icon: Icon(
              activate ? Icons.check_circle_outline : Icons.block,
              color: activate ? null : scheme.error,
            ),
            title: activate ? '¿Activar la cuenta?' : '¿Desactivar la cuenta?',
            actions: [
              TextButton(
                key: const Key('user_access_cancel'),
                onPressed: isSaving ? null : () => Navigator.of(context).pop(),
                child: const Text('CANCELAR'),
              ),
              FilledButton(
                key: const Key('user_access_confirm'),
                style: activate
                    ? null
                    : FilledButton.styleFrom(
                        backgroundColor: scheme.error,
                        foregroundColor: scheme.onError,
                      ),
                onPressed: isSaving
                    ? null
                    : () => context.read<UserChangeCubit>().setActive(
                        user,
                        isActive: activate,
                      ),
                child: BusyLabel(
                  label: activate ? 'ACTIVAR' : 'DESACTIVAR',
                  isBusy: isSaving,
                ),
              ),
            ],
            children: [
              Text(user.fullName, style: theme.textTheme.titleMedium),
              Text(
                '${user.email} · ${user.roles.displayLabel}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              if (!activate && user.roles.has(UserRole.admin)) ...[
                const DialogWarning(
                  key: Key('user_access_administrator_warning'),
                  message:
                      'Es una cuenta de administrador: también deja de poder '
                      'administrar dispositivos y usuarios.',
                ),
                const SizedBox(height: 16),
              ],
              ConsequenceList(items: activate ? _activating : _deactivating),
              if (state case UserChangeFailed(
                :final failure,
                :final isOutcomeUnknown,
              )) ...[
                const SizedBox(height: 8),
                ConsoleBanner(
                  key: const Key('user_access_error'),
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
