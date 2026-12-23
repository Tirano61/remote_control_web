part of 'deletion_cubit.dart';

/// How the console knows that the thing was deleted.
enum DeletionProof {
  /// The backend answered `204`.
  answered,

  /// The backend answered `404` to the repetition that completed a revocation
  /// left incomplete: it was deleted by the first request.
  completed,

  /// The answer was lost, and the list does not have it any more.
  notListed,
}

/// Where one deletion stands.
sealed class DeletionState extends Equatable {
  const DeletionState();

  /// The `DELETE` may be sent now, by the user.
  bool get canConfirm => false;

  /// The `DELETE` is on its way: the dialog cannot be closed.
  bool get isSending => false;

  @override
  List<Object?> get props => const [];
}

/// Nothing was sent yet.
final class DeletionIdle extends DeletionState {
  const DeletionIdle();

  @override
  bool get canConfirm => true;
}

/// The `DELETE` is on its way. Nothing else can be sent meanwhile.
final class DeletionSending extends DeletionState {
  const DeletionSending({required this.isRepeat});

  /// It completes a revocation that the backend left incomplete.
  final bool isRepeat;

  @override
  bool get isSending => true;

  @override
  List<Object?> get props => [isRepeat];
}

/// It was deleted.
final class DeletionDone extends DeletionState {
  const DeletionDone(this.proof);

  final DeletionProof proof;

  @override
  List<Object?> get props => [proof];
}

/// The backend answered with [failure].
final class DeletionFailed extends DeletionState {
  const DeletionFailed(this.failure, {required this.wasApplied});

  final Failure failure;

  /// It **was** deleted, by this deletion: only its revocation is incomplete,
  /// and repeating completes it.
  final bool wasApplied;

  /// It did not exist any more: somebody else deleted it. There is nothing to
  /// repeat.
  bool get isGone => !wasApplied && failure is NotFoundFailure;

  /// Nothing to repeat either: the session is over.
  @override
  bool get canConfirm => !isGone && failure is! AuthFailure;

  @override
  List<Object?> get props => [failure, wasApplied];
}

/// The answer to the `DELETE` was lost ([failure]): the list is being read to
/// find out whether it was applied. Nothing is sent meanwhile.
final class DeletionChecking extends DeletionState {
  const DeletionChecking(this.failure);

  final Failure failure;

  @override
  List<Object?> get props => [failure];
}

/// The list was read after [failure] and it is still there: it was not
/// deleted, and the user may try again.
final class DeletionStillListed extends DeletionState {
  const DeletionStillListed(this.failure);

  final Failure failure;

  @override
  bool get canConfirm => true;

  @override
  List<Object?> get props => [failure];
}

/// The list could not be read after [failure] either ([checkFailure]). Whether
/// it was deleted is not known, so the `DELETE` is not offered: only reading
/// the list again.
final class DeletionCheckFailed extends DeletionState {
  const DeletionCheckFailed(this.failure, {required this.checkFailure});

  final Failure failure;
  final Failure checkFailure;

  @override
  List<Object?> get props => [failure, checkFailure];
}
