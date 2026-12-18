import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/error/failure.dart';
import '../../../../../core/error/operation_outcome.dart';
import '../../../../../core/error/result.dart';
import '../../../domain/entities/administered_user.dart';
import '../../../domain/entities/new_user.dart';
import '../../../domain/failures/user_administration_failures.dart';
import '../../../domain/usecases/create_user.dart';
import '../../../domain/usecases/set_user_active.dart';

part 'user_change_state.dart';

/// One administrative change of an account: create, activate or deactivate.
///
/// It lives as long as the dialog that asks for it and carries **one** change: a
/// second one is ignored while the first is on its way, and after it was saved.
/// A failed one is never sent again on its own, not even when its answer was
/// lost; only the administrator may repeat it.
///
/// It is not a source of truth: `onUsersChanged` makes the list read the backend
/// again, also when the dialog is already gone, and also after a failure that
/// does not say whether it was applied.
class UserChangeCubit extends Cubit<UserChangeState> {
  UserChangeCubit({
    required CreateUser createUser,
    required SetUserActive setUserActive,
    required void Function() onUsersChanged,
  }) : _createUser = createUser,
       _setUserActive = setUserActive,
       _onUsersChanged = onUsersChanged,
       super(const UserChangeIdle());

  final CreateUser _createUser;
  final SetUserActive _setUserActive;
  final void Function() _onUsersChanged;

  Future<void> create(NewUser user) => _run(() => _createUser(user));

  Future<void> setActive(AdministeredUser user, {required bool isActive}) =>
      _run(() => _setUserActive(user, isActive: isActive));

  Future<void> _run(
    Future<Result<AdministeredUser>> Function() operation,
  ) async {
    if (isClosed || state is UserChangeSaving || state is UserChangeSaved) {
      return;
    }
    emit(const UserChangeSaving());
    final result = await operation();

    switch (result) {
      case Success<AdministeredUser>(:final value):
        _onUsersChanged();
        if (!isClosed) emit(UserChangeSaved(value));
      case Failed<AdministeredUser>(:final failure):
        if (failure.callsForReload) _onUsersChanged();
        if (!isClosed) emit(UserChangeFailed(failure));
    }
  }
}
