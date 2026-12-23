import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../error/failure.dart';
import '../../error/operation_outcome.dart';
import '../../error/result.dart';

part 'deletion_state.dart';

/// One administrative deletion — of a device or of an account — for the dialog
/// that confirms it.
///
/// It sends the `DELETE` only when the user confirms, and never on its own: not
/// a second time while the first is on its way, not after it was done, and not
/// when its answer was lost. Then it reads the list instead ([isStillListed]),
/// and only when the list says that it is still there may the user send it
/// again. A deleted thing is never listed again, so the list decides.
///
/// After a `500` with a `*_REVOCATION_INCOMPLETE` code the thing **is** deleted:
/// repeating completes the revocation, and the backend answers `404` once it is
/// complete. That `404` is the end of this deletion, not somebody else's.
///
/// It is not a source of truth: [onListChanged] makes the list on screen read
/// the backend again — after the deletion, after an answer that contradicts
/// the list, and after the list was checked. It is called even when the dialog
/// is already gone.
class DeletionCubit extends Cubit<DeletionState> {
  DeletionCubit({
    required Future<Result<void>> Function() delete,
    required Future<Result<bool>> Function() isStillListed,
    required void Function() onListChanged,
  }) : _delete = delete,
       _isStillListed = isStillListed,
       _onListChanged = onListChanged,
       super(const DeletionIdle());

  final Future<Result<void>> Function() _delete;
  final Future<Result<bool>> Function() _isStillListed;
  final void Function() _onListChanged;

  /// The backend said that it was deleted, with its revocation incomplete.
  bool _wasApplied = false;

  /// Sends the `DELETE`, when the state allows it.
  Future<void> confirm() async {
    if (isClosed || !state.canConfirm) return;
    emit(DeletionSending(isRepeat: _wasApplied));
    final result = await _delete();

    switch (result) {
      case Success<void>():
        _onListChanged();
        if (!isClosed) emit(const DeletionDone(DeletionProof.answered));
      case Failed<void>(:final failure) when _wasApplied:
        if (failure.callsForReload) _onListChanged();
        if (isClosed) return;
        // Once the revocation is complete the backend answers that it does not
        // exist: that is this deletion, finished.
        emit(
          failure is NotFoundFailure
              ? const DeletionDone(DeletionProof.completed)
              : DeletionFailed(failure, wasApplied: true),
        );
      case Failed<void>(:final failure) when failure.leavesOutcomeUnknown:
        await _check(failure);
      case Failed<void>(:final failure):
        if (failure is RevocationIncompleteFailure) _wasApplied = true;
        if (failure.callsForReload) _onListChanged();
        if (!isClosed) {
          emit(DeletionFailed(failure, wasApplied: _wasApplied));
        }
    }
  }

  /// Reads the list again after a check that could not be made.
  Future<void> check() async {
    if (isClosed) return;
    if (state case DeletionCheckFailed(:final failure)) await _check(failure);
  }

  /// [failure] lost the answer: whether it was applied is in the list.
  Future<void> _check(Failure failure) async {
    if (isClosed) {
      // Nobody is left to tell: the list on screen shows what happened.
      _onListChanged();
      return;
    }
    emit(DeletionChecking(failure));

    switch (await _isStillListed()) {
      case Success<bool>(value: final isListed):
        _onListChanged();
        if (isClosed) return;
        emit(
          isListed
              ? DeletionStillListed(failure)
              : const DeletionDone(DeletionProof.notListed),
        );
      case Failed<bool>(failure: final checkFailure):
        if (!isClosed) {
          emit(DeletionCheckFailed(failure, checkFailure: checkFailure));
        }
    }
  }
}
