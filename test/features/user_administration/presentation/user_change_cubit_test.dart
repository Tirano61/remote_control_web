import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/user_administration/domain/entities/new_user.dart';
import 'package:remote_control_web/features/user_administration/domain/failures/user_administration_failures.dart';
import 'package:remote_control_web/features/user_administration/domain/usecases/create_user.dart';
import 'package:remote_control_web/features/user_administration/domain/usecases/set_user_active.dart';
import 'package:remote_control_web/features/user_administration/presentation/bloc/user_change/user_change_cubit.dart';

import '../../../support/user_administration_test_doubles.dart';

void main() {
  late FakeUserAdministrationRepository backend;
  late int reloads;
  late UserChangeCubit cubit;

  final newUser = NewUser(
    fullName: 'Nueva Persona',
    email: 'nueva@example.com',
    password: secretPassword,
    roles: {UserRole.tecnico},
  );

  setUp(() {
    backend = FakeUserAdministrationRepository([buildAdministeredUser()]);
    reloads = 0;
    cubit = UserChangeCubit(
      createUser: CreateUser(repository: backend),
      setUserActive: SetUserActive(repository: backend),
      onUsersChanged: () => reloads++,
    );
  });

  tearDown(() => cubit.close());

  test('created once, however many times it is asked for', () async {
    final gate = Completer<void>();
    backend.changeGate = gate.future;
    final first = cubit.create(newUser);
    await cubit.create(newUser);
    expect(cubit.state, const UserChangeSaving());
    gate.complete();
    await first;
    await cubit.create(newUser);

    expect(backend.created, hasLength(1));
    expect(cubit.state, isA<UserChangeSaved>());
    expect(reloads, 1);
  });

  test('no state carries the password', () async {
    final states = <UserChangeState>[];
    final subscription = cubit.stream.listen(states.add);
    await cubit.create(newUser);
    await pumpEventQueue();
    await subscription.cancel();

    expect(states, hasLength(2));
    for (final state in states) {
      expect('$state ${state.props}', isNot(contains(secretPassword)));
    }
  });

  for (final (failure, isUnknown, reads) in const [
    (NetworkFailure(), true, 1),
    (TimeoutFailure(), true, 1),
    (ServerFailure(), true, 1),
    (UnexpectedFailure(), true, 1),
    // It says by itself that the change was saved.
    (UserRevocationIncompleteFailure(), false, 1),
    (UserEmailTakenFailure(), false, 1),
    (ValidationFailure(), false, 1),
    (ForbiddenFailure(), false, 1),
    (NotFoundFailure(), false, 1),
    (ConflictFailure(), false, 1),
    (TooManyRequestsFailure(), false, 0),
    (AuthFailure(), false, 0),
  ]) {
    test('${failure.runtimeType}: nothing is sent again on its own', () async {
      backend.changeFailure = failure;

      await cubit.create(newUser);

      final state = cubit.state as UserChangeFailed;
      expect(state.isOutcomeUnknown, isUnknown);
      expect(backend.created, hasLength(1));
      expect(reloads, reads);

      // The administrator may.
      backend.changeFailure = null;
      await cubit.create(newUser);
      expect(cubit.state, isA<UserChangeSaved>());
    });
  }

  test('an answer after the dialog closed only reloads the list', () async {
    final gate = Completer<void>();
    backend.changeGate = gate.future;
    final pending = cubit.setActive(buildAdministeredUser(), isActive: false);
    await cubit.close();
    gate.complete();
    await pending;

    expect(cubit.state, isNot(isA<UserChangeSaved>()));
    expect(reloads, 1);
  });
}
