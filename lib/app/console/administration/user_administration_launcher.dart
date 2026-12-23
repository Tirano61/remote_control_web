import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/presentation/deletion/deletion_cubit.dart';
import '../../../features/auth/presentation/bloc/user_session/user_session_bloc.dart';
import '../../../features/auth/presentation/widgets/session_dialog.dart';
import '../../../features/user_administration/domain/entities/administered_user.dart';
import '../../../features/user_administration/presentation/bloc/password_change/password_change_cubit.dart';
import '../../../features/user_administration/presentation/bloc/user_change/user_change_cubit.dart';
import '../../../features/user_administration/presentation/bloc/user_list/user_list_cubit.dart';
import '../../../features/user_administration/presentation/widgets/user_access_dialog.dart';
import '../../../features/user_administration/presentation/widgets/user_delete_dialog.dart';
import '../../../features/user_administration/presentation/widgets/user_form_dialog.dart';
import '../../../features/user_administration/presentation/widgets/user_password_dialog.dart';
import '../../composition_root.dart';
import 'administration_notice.dart';

/// Shown on the login page after the administrator changed their own password:
/// the backend revoked every session of the account, this one included.
const String kOwnPasswordChangedNotice =
    'Cambiaste tu contraseña: el servidor cerró tu sesión en todas partes y, '
    'si atendías una asistencia, la finalizó. Inicia sesión con la contraseña '
    'nueva.';

/// The same when the backend saved it but did not finish the revocation
/// (`500 USER_REVOCATION_INCOMPLETE`): the token of this session is refused
/// already, and repeating the change finishes it.
const String kOwnPasswordRevocationIncompleteNotice =
    'Tu contraseña cambió, pero el servidor no terminó de cerrar todas tus '
    'sesiones y conexiones. Inicia sesión con la contraseña nueva y repite el '
    'cambio para completarlo.';

/// Opens the dialogs of the administration of accounts.
///
/// Each one gets a cubit of its own, closed with it. Afterwards [users] reads the
/// backend again: nothing is copied from the answer into the list.
class UserAdministrationLauncher {
  const UserAdministrationLauncher({
    required this.dependencies,
    required this.users,
  });

  final AppDependencies dependencies;
  final UserListCubit users;

  Future<void> createUser(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final outcome = await _open<UserFormOutcome>(
      context,
      const UserFormDialog(),
    );
    switch (outcome) {
      case UserFormCreated(:final user):
        announceAdministration(
          messenger,
          'Cuenta creada: ${user.fullName} (${user.email}).',
        );
      case UserFormLookupRequested(:final email):
        users.showOnly(email);
      case null:
    }
  }

  /// Activates an inactive account, or deactivates an active one.
  Future<void> changeAccess(BuildContext context, AdministeredUser user) async {
    // Captured now: the row that opened the dialog may be gone by the end, left
    // out by the very filter the change no longer matches.
    final messenger = ScaffoldMessenger.maybeOf(context);
    final changed = await _open<AdministeredUser>(
      context,
      UserAccessDialog(user: user, activate: !user.isActive),
    );
    if (changed == null) return;
    announceAdministration(
      messenger,
      'La cuenta de ${changed.fullName} quedó '
      '${changed.isActive ? 'activa' : 'desactivada'}.',
    );
  }

  /// Sets a new password for [user]: anybody's, active or not, and the
  /// administrator's own.
  ///
  /// For another account nothing changes here. For the own one the backend
  /// revokes this very session, and the user session is told so — with the
  /// session that opened the dialog, so that a later one is left alone.
  Future<void> changePassword(
    BuildContext context,
    AdministeredUser user,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final sessionBloc = context.read<UserSessionBloc>();
    final opened = sessionBloc.state;
    if (opened is! UserSessionAuthenticated) return;
    final isOwnAccount = opened.user.id == user.id;

    final changed = await showSessionDialog<bool>(
      context,
      builder: (_) => BlocProvider<PasswordChangeCubit>(
        create: (_) => dependencies.createPasswordChangeCubit(
          user: user,
          isOwnAccount: isOwnAccount,
          onUsersChanged: users.refresh,
          onOwnPasswordChanged: ({required isRevocationIncomplete}) =>
              sessionBloc.add(
                UserSessionPasswordChanged(
                  session: opened.session,
                  notice: isRevocationIncomplete
                      ? kOwnPasswordRevocationIncompleteNotice
                      : kOwnPasswordChangedNotice,
                ),
              ),
        ),
        child: const UserPasswordDialog(),
      ),
    );
    if (changed != true || isOwnAccount) return;
    announceAdministration(
      messenger,
      'Se cambió la contraseña de ${user.fullName} (${user.email}). Sus '
      'sesiones abiertas se cerraron.',
    );
  }

  /// Deletes the account of [user] for good, after its dialog.
  ///
  /// Never the administrator's own: the backend refuses it
  /// (`409 USER_SELF_DELETION`), and it is not offered.
  Future<void> deleteUser(BuildContext context, AdministeredUser user) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final session = context.read<UserSessionBloc>().state;
    if (session is! UserSessionAuthenticated || session.user.id == user.id) {
      return;
    }
    final proof = await showSessionDialog<DeletionProof>(
      context,
      builder: (_) => BlocProvider<DeletionCubit>(
        create: (_) => dependencies.createUserDeletionCubit(
          user: user,
          onUsersChanged: users.refresh,
        ),
        child: UserDeleteDialog(user: user),
      ),
    );
    if (proof == null) return;
    announceAdministration(
      messenger,
      proof == DeletionProof.notListed
          ? 'No llegó la respuesta del servidor, pero la cuenta de '
                '${user.fullName} (${user.email}) ya no figura en el listado: '
                'quedó eliminada.'
          : 'Se eliminó la cuenta de ${user.fullName} (${user.email}).',
    );
  }

  Future<T?> _open<T>(BuildContext context, Widget dialog) =>
      showSessionDialog<T>(
        context,
        builder: (_) => BlocProvider<UserChangeCubit>(
          create: (_) =>
              dependencies.createUserChangeCubit(onUsersChanged: users.refresh),
          child: dialog,
        ),
      );
}
