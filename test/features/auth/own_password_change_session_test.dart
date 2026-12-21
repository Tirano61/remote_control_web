import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/domain/usecases/log_out.dart';
import 'package:remote_control_web/features/auth/domain/usecases/restore_session.dart';
import 'package:remote_control_web/features/auth/domain/usecases/verify_session.dart';
import 'package:remote_control_web/features/auth/presentation/bloc/user_session/user_session_bloc.dart';

import '../../support/auth_test_doubles.dart';

Future<void> settle() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// WEB Prompt 43: the administrator changes the password of their own account.
/// The backend has revoked the session that asked by the time it answers `204`,
/// and says so: the session ends here without asking anything, and only that
/// one.
void main() {
  const notice = 'Cambiaste tu contraseña.';
  const revokedNotice = 'Revocada.';

  final admin = buildSession(
    user: buildUser(
      id: 'a0000000-0000-4000-8000-0000000000aa',
      email: 'admin@example.com',
      fullName: 'Administrador',
      roles: const [UserRole.admin],
    ),
    token: 'admin-jwt',
  );

  late FakeAuthRemoteDataSource remote;
  late InMemoryUserTokenStorage storage;
  late AuthRepositoryImpl repository;
  late UserSessionBloc bloc;

  setUp(() async {
    remote = FakeAuthRemoteDataSource();
    storage = InMemoryUserTokenStorage();
    repository = AuthRepositoryImpl(
      remoteDataSource: remote,
      tokenStorage: storage,
    );
    bloc = UserSessionBloc(
      restoreSession: RestoreSession(repository: repository),
      logOut: LogOut(repository: repository),
      verifySession: VerifySession(repository: repository),
    );
    await repository.keepSession(admin);
    bloc.add(UserSessionSignedIn(admin));
    await settle();
  });

  tearDown(() => bloc.close());

  /// What the data layer does when the backend answers `204` to the change.
  void passwordChanged({String token = 'admin-jwt'}) {
    repository.tokenRejected(token);
    bloc.add(UserSessionPasswordChanged(session: admin, notice: notice));
  }

  test('the session that asked ends at once, with its reason, and nothing is '
      'asked', () async {
    passwordChanged();
    await settle();

    expect(bloc.state, const UserSessionUnauthenticated(notice: notice));
    expect(storage.token, isNull);
    expect(remote.checkStatusTokens, isEmpty);
    expect(remote.loginCalls, isEmpty);
  });

  test('a token stored since by another tab, a login with the new password, '
      'stays', () async {
    storage.signInFromAnotherTab(
      buildSession(user: admin.user, token: 'login-with-the-new-password'),
    );
    await settle();
    expect(bloc.state, isA<UserSessionAuthenticated>());

    passwordChanged();
    await settle();

    expect(bloc.state, const UserSessionUnauthenticated(notice: notice));
    expect(storage.token, 'login-with-the-new-password');
  });

  test(
    'an answer about a session that was replaced here changes nothing',
    () async {
      bloc.add(const UserSessionSignOutRequested());
      await settle();
      final later = buildSession(user: admin.user, token: 'later-login-jwt');
      await repository.keepSession(later);
      bloc.add(UserSessionSignedIn(later));
      await settle();

      passwordChanged();
      await settle();

      expect(bloc.state, UserSessionAuthenticated(later));
      expect(storage.token, 'later-login-jwt');
    },
  );

  test('another user signed in from another tab: their session is not '
      'touched, and neither is the reason this one ended', () async {
    storage.signInFromAnotherTab(technicianSession);
    // What the console does when the browser says the storage changed.
    bloc.add(const UserSessionStoreChanged());
    await settle();
    expect(
      bloc.state,
      const UserSessionUnauthenticated(notice: kReplacedInAnotherTabNotice),
    );

    passwordChanged();
    await settle();

    expect(
      bloc.state,
      const UserSessionUnauthenticated(notice: kReplacedInAnotherTabNotice),
    );
    expect(storage.token, technicianSession.token);
  });

  test('the socket the change closed got there first: only the reason is '
      'made precise', () async {
    remote.checkStatusError = unauthorized;
    bloc.add(
      const UserSessionVerificationRequested(noticeIfRevoked: revokedNotice),
    );
    await settle();
    expect(bloc.state, const UserSessionUnauthenticated(notice: revokedNotice));

    passwordChanged();
    await settle();

    expect(bloc.state, const UserSessionUnauthenticated(notice: notice));
    expect(storage.token, isNull);
  });

  test('so did a 401 of another request', () async {
    bloc.add(const UserSessionInvalidated(notice: revokedNotice));
    await settle();

    passwordChanged();
    await settle();

    expect(bloc.state, const UserSessionUnauthenticated(notice: notice));
  });

  test(
    'a sign out of the user, or a new login since, keeps what it says',
    () async {
      bloc.add(const UserSessionInvalidated(notice: revokedNotice));
      await settle();
      final later = buildSession(user: admin.user, token: 'later-login-jwt');
      await repository.keepSession(later);
      bloc.add(UserSessionSignedIn(later));
      await settle();
      bloc.add(const UserSessionSignOutRequested());
      await settle();

      passwordChanged();
      await settle();

      expect(bloc.state, const UserSessionUnauthenticated());
    },
  );

  test('a verification still on its way when the change is answered is '
      'dropped', () async {
    final gate = Completer<void>();
    remote
      ..checkStatusGate = gate.future
      ..checkStatusError = unauthorized;
    bloc.add(
      const UserSessionVerificationRequested(noticeIfRevoked: revokedNotice),
    );
    await settle();

    passwordChanged();
    await settle();
    gate.complete();
    await settle();

    expect(bloc.state, const UserSessionUnauthenticated(notice: notice));
  });

  test('the event never prints the token', () {
    final event = UserSessionPasswordChanged(session: admin, notice: notice);
    expect('$event', isNot(contains('admin-jwt')));
  });
}
