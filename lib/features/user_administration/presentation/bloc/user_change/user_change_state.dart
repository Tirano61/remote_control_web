part of 'user_change_cubit.dart';

/// Where one administrative change of an account stands. Never what was typed.
sealed class UserChangeState extends Equatable {
  const UserChangeState();

  bool get isSaving => this is UserChangeSaving;

  @override
  List<Object?> get props => const [];
}

/// Nothing was sent yet.
final class UserChangeIdle extends UserChangeState {
  const UserChangeIdle();
}

/// The request is on its way. Nothing else can be sent meanwhile.
final class UserChangeSaving extends UserChangeState {
  const UserChangeSaving();
}

/// The backend applied it and answered with [user].
final class UserChangeSaved extends UserChangeState {
  const UserChangeSaved(this.user);

  final AdministeredUser user;

  @override
  List<Object?> get props => [user];
}

final class UserChangeFailed extends UserChangeState {
  const UserChangeFailed(this.failure);

  final Failure failure;

  /// The backend may have applied the change even so.
  bool get isOutcomeUnknown =>
      failure is! UserRevocationIncompleteFailure &&
      failure.leavesOutcomeUnknown;

  @override
  List<Object?> get props => [failure];
}
