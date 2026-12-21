part of 'password_change_cubit.dart';

/// Where one change of a password stands. Never the password.
sealed class PasswordChangeState extends Equatable {
  const PasswordChangeState();

  bool get isSending => this is PasswordChangeSending;

  @override
  List<Object?> get props => const [];
}

/// Nothing was sent yet.
final class PasswordChangeIdle extends PasswordChangeState {
  const PasswordChangeIdle();
}

/// The request is on its way. Nothing else can be sent meanwhile.
final class PasswordChangeSending extends PasswordChangeState {
  const PasswordChangeSending();
}

/// The backend answered `204`: the password is the new one, and every token the
/// account had is refused.
final class PasswordChangeDone extends PasswordChangeState {
  const PasswordChangeDone({required this.isOwnAccount});

  /// The administrator's own: this session is one of those revoked.
  final bool isOwnAccount;

  @override
  List<Object?> get props => [isOwnAccount];
}

final class PasswordChangeFailed extends PasswordChangeState {
  const PasswordChangeFailed(this.failure);

  final Failure failure;

  /// The answer never arrived, or came from something in between: the password
  /// may have changed even so.
  bool get isOutcomeUnknown =>
      failure is! UserRevocationIncompleteFailure &&
      failure.leavesOutcomeUnknown;

  @override
  List<Object?> get props => [failure];
}
