import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/user_administration/domain/failures/user_administration_failures.dart';
import 'package:remote_control_web/features/user_administration/domain/usecases/change_user_password.dart';
import 'package:remote_control_web/features/user_administration/presentation/bloc/password_change/password_change_cubit.dart';

import '../../../support/user_administration_test_doubles.dart';

/// WEB Prompt 43: one change of a password, for one dialog.
void main() {
  const newPassword = 'NuevaClave-2026';

  late FakeUserAdministrationRepository backend;
  late int reloads;
  late List<bool> ownChanges;

  setUp(() {
    backend = FakeUserAdministrationRepository([buildAdministeredUser()]);
    reloads = 0;
    ownChanges = [];
  });

  PasswordChangeCubit build({bool isOwnAccount = false}) => PasswordChangeCubit(
    changeUserPassword: ChangeUserPassword(repository: backend),
    user: buildAdministeredUser(),
    isOwnAccount: isOwnAccount,
    onUsersChanged: () => reloads++,
    onOwnPasswordChanged: ({required isRevocationIncomplete}) =>
        ownChanges.add(isRevocationIncomplete),
  );

  test('sent once, however many times it is asked for', () async {
    final cubit = build();
    addTearDown(cubit.close);
    final gate = Completer<void>();
    backend.changeGate = gate.future;

    final first = cubit.submit(newPassword);
    await cubit.submit(newPassword);
    await cubit.submit(newPassword);
    expect(cubit.state, const PasswordChangeSending());
    gate.complete();
    await first;
    await cubit.submit(newPassword);

    expect(backend.passwordChanges, hasLength(1));
    expect(cubit.state, const PasswordChangeDone(isOwnAccount: false));
  });

  test('another account: the session of the administrator is not told '
      'anything, and the list is not read again', () async {
    final cubit = build();
    addTearDown(cubit.close);

    await cubit.submit(newPassword);

    expect(backend.passwordChanges.single.isOwnAccount, isFalse);
    expect(ownChanges, isEmpty);
    expect(reloads, 0);
  });

  test('the own account: its session is told, once', () async {
    final cubit = build(isOwnAccount: true);
    addTearDown(cubit.close);

    await cubit.submit(newPassword);

    expect(backend.passwordChanges.single.isOwnAccount, isTrue);
    expect(ownChanges, [false]);
    expect(cubit.state, const PasswordChangeDone(isOwnAccount: true));
  });

  test('USER_REVOCATION_INCOMPLETE of the own account: saved, so its session '
      'is over too, and nothing is sent again', () async {
    final cubit = build(isOwnAccount: true);
    addTearDown(cubit.close);
    backend.changeFailure = const UserRevocationIncompleteFailure();

    await cubit.submit(newPassword);

    expect(ownChanges, [true]);
    expect(backend.passwordChanges, hasLength(1));
    final state = cubit.state as PasswordChangeFailed;
    expect(state.isOutcomeUnknown, isFalse);
  });

  test('USER_REVOCATION_INCOMPLETE of another account: said, and left to the '
      'administrator', () async {
    final cubit = build();
    addTearDown(cubit.close);
    backend.changeFailure = const UserRevocationIncompleteFailure();

    await cubit.submit(newPassword);

    expect(ownChanges, isEmpty);
    expect(backend.passwordChanges, hasLength(1));
    expect(
      (cubit.state as PasswordChangeFailed).failure,
      isA<UserRevocationIncompleteFailure>(),
    );
  });

  for (final (failure, isUnknown, reads) in [
    (const NetworkFailure(), true, 0),
    (const TimeoutFailure(), true, 0),
    (const ServerFailure(), true, 0),
    (const UnexpectedFailure(), true, 0),
    (const ValidationFailure(), false, 0),
    (const ForbiddenFailure(), false, 0),
    // The account is gone: the only answer the list contradicts.
    (const NotFoundFailure(), false, 1),
    (const TooManyRequestsFailure(), false, 0),
    (PasswordChangeRateLimitedFailure(const Duration(seconds: 6)), false, 0),
    (const AuthFailure(), false, 0),
  ]) {
    test('${failure.runtimeType}: nothing is sent again on its own', () async {
      final cubit = build(isOwnAccount: true);
      addTearDown(cubit.close);
      backend.changeFailure = failure;

      await cubit.submit(newPassword);

      final state = cubit.state as PasswordChangeFailed;
      expect(state.isOutcomeUnknown, isUnknown);
      expect(backend.passwordChanges, hasLength(1));
      expect(reloads, reads);
      // Not known, or refused: the session is left to what the backend says.
      expect(ownChanges, isEmpty);

      // The administrator may.
      backend.changeFailure = null;
      await cubit.submit(newPassword);
      expect(cubit.state, const PasswordChangeDone(isOwnAccount: true));
      expect(backend.passwordChanges, hasLength(2));
    });
  }

  test('an invalid password is never sent', () async {
    final cubit = build();
    addTearDown(cubit.close);

    await cubit.submit('Abcdef123');

    expect(backend.changeCount, 0);
    expect(
      (cubit.state as PasswordChangeFailed).failure,
      const ValidationFailure('Mínimo 10 caracteres.'),
    );
  });

  test('no state carries the password', () async {
    final cubit = build();
    final states = <PasswordChangeState>[];
    final subscription = cubit.stream.listen(states.add);
    await cubit.submit(newPassword);
    backend.changeFailure = const NetworkFailure();
    await cubit.close();
    await subscription.cancel();

    expect(states, hasLength(2));
    for (final state in states) {
      expect('$state ${state.props}', isNot(contains(newPassword)));
    }
  });

  test('an answer after the dialog closed still tells the session of the own '
      'account, and shows nothing', () async {
    final cubit = build(isOwnAccount: true);
    final gate = Completer<void>();
    backend.changeGate = gate.future;
    final pending = cubit.submit(newPassword);
    await cubit.close();
    gate.complete();
    await pending;

    expect(cubit.state, const PasswordChangeSending());
    expect(ownChanges, [false]);
  });
}
