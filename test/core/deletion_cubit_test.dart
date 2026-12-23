import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/core/presentation/deletion/deletion_cubit.dart';

/// A backend whose answers the test gives, one by one.
class _Backend {
  final List<Completer<Result<void>>> deletes = [];
  final List<Completer<Result<bool>>> checks = [];
  int reloads = 0;

  Future<Result<void>> delete() {
    final answer = Completer<Result<void>>();
    deletes.add(answer);
    return answer.future;
  }

  Future<Result<bool>> isStillListed() {
    final answer = Completer<Result<bool>>();
    checks.add(answer);
    return answer.future;
  }

  DeletionCubit cubit() => DeletionCubit(
    delete: delete,
    isStillListed: isStillListed,
    onListChanged: () => reloads++,
  );

  Future<void> answer(Result<void> result) async {
    deletes.last.complete(result);
    await pumpEventQueue();
  }

  Future<void> list(Result<bool> result) async {
    checks.last.complete(result);
    await pumpEventQueue();
  }
}

const _done = Success<void>(null);

void main() {
  late _Backend backend;
  late DeletionCubit cubit;

  setUp(() {
    backend = _Backend();
    cubit = backend.cubit();
  });

  tearDown(() => cubit.close());

  test('nothing is sent until the user confirms', () {
    expect(cubit.state, const DeletionIdle());
    expect(cubit.state.canConfirm, isTrue);
    expect(backend.deletes, isEmpty);
  });

  test('204: deleted, and the list read again', () async {
    unawaited(cubit.confirm());
    expect(cubit.state, const DeletionSending(isRepeat: false));
    expect(cubit.state.isSending, isTrue);
    expect(cubit.state.canConfirm, isFalse);

    await backend.answer(_done);

    expect(cubit.state, const DeletionDone(DeletionProof.answered));
    expect(backend.reloads, 1);
    expect(backend.checks, isEmpty);
  });

  test('a double click, Enter or a key held down send one request', () async {
    unawaited(cubit.confirm());
    unawaited(cubit.confirm());
    unawaited(cubit.confirm());
    expect(backend.deletes, hasLength(1));

    await backend.answer(_done);
    await cubit.confirm();
    expect(backend.deletes, hasLength(1));
  });

  group('the backend answered: nothing to check', () {
    test('409: nothing applied, the list read again, and it may be '
        'repeated', () async {
      unawaited(cubit.confirm());
      await backend.answer(const Failed(ConflictFailure('asistencia')));

      expect(
        cubit.state,
        const DeletionFailed(ConflictFailure('asistencia'), wasApplied: false),
      );
      expect(cubit.state.canConfirm, isTrue);
      expect(backend.reloads, 1);
      expect(backend.checks, isEmpty);

      unawaited(cubit.confirm());
      expect(backend.deletes, hasLength(2));
      await backend.answer(_done);
      expect(cubit.state, const DeletionDone(DeletionProof.answered));
    });

    test('429: nothing applied, and nothing more is asked for', () async {
      unawaited(cubit.confirm());
      await backend.answer(const Failed(TooManyRequestsFailure()));

      expect(cubit.state.canConfirm, isTrue);
      expect(backend.reloads, 0);
      expect(backend.checks, isEmpty);
    });

    test('401: the session is over, nothing to repeat nor read', () async {
      unawaited(cubit.confirm());
      await backend.answer(const Failed(AuthFailure()));

      expect(cubit.state, isA<DeletionFailed>());
      expect(cubit.state.canConfirm, isFalse);
      expect(backend.reloads, 0);
    });

    test('404: somebody else deleted it — nothing to repeat', () async {
      unawaited(cubit.confirm());
      await backend.answer(const Failed(NotFoundFailure()));

      final state = cubit.state as DeletionFailed;
      expect(state.isGone, isTrue);
      expect(state.canConfirm, isFalse);
      expect(backend.reloads, 1);
    });

    test('400 and 403: nothing applied', () async {
      for (final failure in const [ValidationFailure(), ForbiddenFailure()]) {
        final other = backend.cubit();
        unawaited(other.confirm());
        await backend.answer(Failed(failure));
        expect(other.state.canConfirm, isTrue, reason: '$failure');
        await other.close();
      }
    });
  });

  group('the revocation was left incomplete', () {
    const incomplete = RevocationIncompleteFailure();

    test('it IS deleted: offered again to complete it, and the 404 that '
        'follows is this deletion, finished', () async {
      unawaited(cubit.confirm());
      await backend.answer(const Failed(incomplete));

      expect(cubit.state, const DeletionFailed(incomplete, wasApplied: true));
      expect(cubit.state.canConfirm, isTrue);
      expect(backend.checks, isEmpty);
      expect(backend.reloads, 1);

      unawaited(cubit.confirm());
      expect(cubit.state, const DeletionSending(isRepeat: true));
      await backend.answer(const Failed(NotFoundFailure()));

      expect(cubit.state, const DeletionDone(DeletionProof.completed));
      expect(backend.deletes, hasLength(2));
      expect(backend.reloads, 2);
    });

    test('incomplete again: still deleted, still offered', () async {
      unawaited(cubit.confirm());
      await backend.answer(const Failed(incomplete));
      unawaited(cubit.confirm());
      await backend.answer(const Failed(incomplete));

      expect(cubit.state, const DeletionFailed(incomplete, wasApplied: true));
    });

    test('the answer to the repetition is lost: it is still known to be '
        'deleted, and the list is not needed to say so', () async {
      unawaited(cubit.confirm());
      await backend.answer(const Failed(incomplete));
      unawaited(cubit.confirm());
      await backend.answer(const Failed(NetworkFailure()));

      expect(
        cubit.state,
        const DeletionFailed(NetworkFailure(), wasApplied: true),
      );
      expect(cubit.state.canConfirm, isTrue);
      expect(backend.checks, isEmpty);
    });
  });

  group('the answer was lost', () {
    for (final failure in const [
      NetworkFailure(),
      TimeoutFailure(),
      ServerFailure(),
      UnexpectedFailure(),
    ]) {
      test('${failure.runtimeType}: the list is read before anything else, '
          'and nothing is sent meanwhile', () async {
        unawaited(cubit.confirm());
        await backend.answer(Failed(failure));

        expect(cubit.state, DeletionChecking(failure));
        expect(cubit.state.canConfirm, isFalse);
        expect(cubit.state.isSending, isFalse);
        expect(backend.checks, hasLength(1));
        await cubit.confirm();
        expect(backend.deletes, hasLength(1));
      });
    }

    test('still listed: it was not deleted, and may be tried again', () async {
      unawaited(cubit.confirm());
      await backend.answer(const Failed(NetworkFailure()));
      await backend.list(const Success(true));

      expect(cubit.state, const DeletionStillListed(NetworkFailure()));
      expect(cubit.state.canConfirm, isTrue);
      expect(backend.reloads, 1);
      expect(backend.deletes, hasLength(1));

      unawaited(cubit.confirm());
      await backend.answer(_done);
      expect(cubit.state, const DeletionDone(DeletionProof.answered));
      expect(backend.deletes, hasLength(2));
    });

    test('not listed any more: it was deleted, and nothing is sent '
        'again', () async {
      unawaited(cubit.confirm());
      await backend.answer(const Failed(TimeoutFailure()));
      await backend.list(const Success(false));

      expect(cubit.state, const DeletionDone(DeletionProof.notListed));
      expect(backend.deletes, hasLength(1));
      expect(backend.reloads, 1);
    });

    test('the list cannot be read either: not known, so only the list is '
        'offered again', () async {
      unawaited(cubit.confirm());
      await backend.answer(const Failed(NetworkFailure()));
      await backend.list(const Failed(TimeoutFailure()));

      expect(
        cubit.state,
        const DeletionCheckFailed(
          NetworkFailure(),
          checkFailure: TimeoutFailure(),
        ),
      );
      expect(cubit.state.canConfirm, isFalse);
      await cubit.confirm();
      expect(backend.deletes, hasLength(1));
      expect(backend.reloads, 0);

      unawaited(cubit.check());
      expect(cubit.state, const DeletionChecking(NetworkFailure()));
      await backend.list(const Success(true));
      expect(cubit.state, const DeletionStillListed(NetworkFailure()));
      expect(backend.deletes, hasLength(1));
    });

    test('check() does nothing unless a check failed', () async {
      await cubit.check();
      expect(backend.checks, isEmpty);
      expect(cubit.state, const DeletionIdle());
    });
  });

  group('the dialog goes before the answer', () {
    test('deleted: the list is read all the same', () async {
      unawaited(cubit.confirm());
      await cubit.close();
      await backend.answer(_done);

      expect(backend.reloads, 1);
    });

    test('answer lost: nobody is left to tell, the list says it', () async {
      unawaited(cubit.confirm());
      await cubit.close();
      await backend.answer(const Failed(NetworkFailure()));

      expect(backend.checks, isEmpty);
      expect(backend.reloads, 1);
    });

    test('while the list is read: it is read for the list too', () async {
      unawaited(cubit.confirm());
      await backend.answer(const Failed(NetworkFailure()));
      await cubit.close();
      await backend.list(const Success(false));

      expect(backend.reloads, 1);
    });

    test('a 401 asks for nothing', () async {
      unawaited(cubit.confirm());
      await cubit.close();
      await backend.answer(const Failed(AuthFailure()));

      expect(backend.reloads, 0);
    });
  });
}
