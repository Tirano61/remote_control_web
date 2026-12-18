import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../features/auth/presentation/widgets/session_dialog.dart';
import '../../../features/user_administration/domain/entities/administered_user.dart';
import '../../../features/user_administration/presentation/bloc/user_change/user_change_cubit.dart';
import '../../../features/user_administration/presentation/bloc/user_list/user_list_cubit.dart';
import '../../../features/user_administration/presentation/widgets/user_access_dialog.dart';
import '../../../features/user_administration/presentation/widgets/user_form_dialog.dart';
import '../../composition_root.dart';
import 'administration_notice.dart';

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
