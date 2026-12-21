import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/error/failure.dart';
import '../../../../../core/error/operation_outcome.dart';
import '../../../../../core/error/result.dart';
import '../../../domain/entities/administered_user.dart';
import '../../../domain/failures/user_administration_failures.dart';
import '../../../domain/usecases/change_user_password.dart';

part 'password_change_state.dart';

/// One change of the password of [user], for the dialog that asks for it.
///
/// It lives as long as that dialog and carries **one** change: a second one is
/// ignored while the first is on its way, and after it was done. A failed one is
/// never sent again on its own, not even when its answer was lost: only the
/// administrator may repeat it.
///
/// The password is an argument of [submit] and nothing else: no state, no field,
/// no log holds it.
///
/// What the change does to the session of the administrator is not decided
/// here: [onOwnPasswordChanged] tells whoever owns that session, also when the
/// dialog is already gone, and it is up to them to check that the session is
/// still the one that asked.
class PasswordChangeCubit extends Cubit<PasswordChangeState> {
  PasswordChangeCubit({
    required ChangeUserPassword changeUserPassword,
    required this.user,
    required this.isOwnAccount,
    required void Function() onUsersChanged,
    required void Function({required bool isRevocationIncomplete})
    onOwnPasswordChanged,
  }) : _changeUserPassword = changeUserPassword,
       _onUsersChanged = onUsersChanged,
       _onOwnPasswordChanged = onOwnPasswordChanged,
       super(const PasswordChangeIdle());

  /// The account whose password changes.
  final AdministeredUser user;

  /// [user] is the administrator using the console.
  final bool isOwnAccount;

  final ChangeUserPassword _changeUserPassword;
  final void Function() _onUsersChanged;
  final void Function({required bool isRevocationIncomplete})
  _onOwnPasswordChanged;

  Future<void> submit(String newPassword) async {
    if (isClosed ||
        state is PasswordChangeSending ||
        state is PasswordChangeDone) {
      return;
    }
    emit(const PasswordChangeSending());
    final result = await _changeUserPassword(
      user,
      newPassword: newPassword,
      isOwnAccount: isOwnAccount,
    );

    switch (result) {
      case Success<void>():
        // Nothing in the list changes: the backend answers the same account.
        if (isOwnAccount) _onOwnPasswordChanged(isRevocationIncomplete: false);
        if (!isClosed) emit(PasswordChangeDone(isOwnAccount: isOwnAccount));
      case Failed<void>(:final failure):
        if (isOwnAccount && failure is UserRevocationIncompleteFailure) {
          // Saved: the token of this session is refused already.
          _onOwnPasswordChanged(isRevocationIncomplete: true);
        } else if (failure is NotFoundFailure) {
          // The only answer the list on screen contradicts.
          _onUsersChanged();
        }
        if (!isClosed) emit(PasswordChangeFailed(failure));
    }
  }
}
