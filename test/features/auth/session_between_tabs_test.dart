import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_session.dart';
import 'package:remote_control_web/features/auth/domain/repositories/auth_repository.dart';
import 'package:remote_control_web/features/auth/domain/usecases/log_in.dart';
import 'package:remote_control_web/features/auth/domain/usecases/log_out.dart';
import 'package:remote_control_web/features/auth/domain/usecases/restore_session.dart';
import 'package:remote_control_web/features/auth/domain/usecases/verify_session.dart';
import 'package:remote_control_web/features/auth/presentation/bloc/user_session/user_session_bloc.dart';
import 'package:remote_control_web/features/remote_session/data/datasources/remote_sessions_remote_data_source.dart';
import 'package:remote_control_web/features/remote_session/data/repositories/remote_session_repository_impl.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_close_outcome.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/close_remote_session.dart';

import '../../support/auth_test_doubles.dart';
import '../../support/recording_api.dart';

Future<void> settle() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

UserSession renewed(UserSession session, String token) =>
    buildSession(user: session.user, token: token);

/// WEB Prompt 40: the tabs of a browser profile share one stored token. What
/// another tab does to it, seen from a tab whose user is the administrator.
void main() {
  late FakeAuthRemoteDataSource remote;
  late InMemoryUserTokenStorage storage;
  late AuthRepositoryImpl repository;

  setUp(() async {
    remote = FakeAuthRemoteDataSource();
    storage = InMemoryUserTokenStorage();
    repository = AuthRepositoryImpl(
      remoteDataSource: remote,
      tokenStorage: storage,
    );
    await repository.keepSession(adminSession);
  });

  group('the token this tab uses', () {
    test('is never the one of another user', () async {
      expect(await repository.currentToken(), 'admin-jwt');

      // Already so before this tab is told anything.
      storage.stored = null;
      storage.signInFromAnotherTab(technicianSession);

      expect(await repository.currentToken(), isNull);
      expect(
        await repository.storedSessionOwner(),
        StoredSessionOwner.anotherUser,
      );
    });

    test('is the newest one of the same user, whoever renewed it', () async {
      storage.signInFromAnotherTab(renewed(adminSession, 'renewed-jwt'));

      expect(await repository.currentToken(), 'renewed-jwt');
      expect(
        await repository.storedSessionOwner(),
        StoredSessionOwner.thisUser,
      );
    });

    test('is none once the session of this tab ended', () async {
      await repository.logOut();
      storage.signInFromAnotherTab(renewed(adminSession, 'another-tab-jwt'));

      expect(await repository.currentToken(), isNull);
    });
  });

  test('a FINALIZAR still pending is not settled in the name of another user, '
      'whose 404 would read as "already closed"', () async {
    final api = buildRecordingClient(statusCode: 404);
    final close = CloseRemoteSession(
      repository: RemoteSessionRepositoryImpl(
        remoteDataSource: RemoteSessionsRemoteDataSourceImpl(
          apiClient: api.client,
        ),
        tokenProvider: repository,
      ),
    );
    storage.signInFromAnotherTab(technicianSession);

    final outcome = await close(remoteSessionId: 'the-session-of-the-admin');

    expect(outcome, isA<RemoteSessionCloseUnconfirmed>());
    expect(api.adapter.callCount, 0);
  });

  group('a token that is not this session is left alone', () {
    test('by a sign out', () async {
      storage.signInFromAnotherTab(technicianSession);

      await repository.logOut();

      expect(storage.token, 'tecnico-jwt');
    });

    test('by a 401 about an older one, also of the same user', () async {
      // Signed in again elsewhere; a request that left before is refused now.
      storage.signInFromAnotherTab(renewed(adminSession, 'new-login-jwt'));
      repository.tokenRejected('admin-jwt');

      await repository.dropRejectedSession();

      expect(storage.token, 'new-login-jwt');
      expect(await repository.currentToken(), isNull);
    });

    test('the refused one is dropped', () async {
      repository.tokenRejected('admin-jwt');

      await repository.dropRejectedSession();

      expect(storage.token, isNull);
    });

    for (final (label, answer) in [
      ('accepted', null),
      ('refused', unauthorized),
    ]) {
      test('by a check-status $label after another user signed in', () async {
        final gate = Completer<void>();
        remote
          ..checkStatusGate = gate.future
          ..checkStatusError = answer
          ..checkStatusResponse = renewed(adminSession, 'renewed-jwt');
        final pending = repository.checkStatus();
        await settle();
        storage.signInFromAnotherTab(technicianSession);
        gate.complete();

        // Whatever the backend said, this tab has no session any more.
        final result = await pending;
        expect((result as Failed<UserSession>).failure, isA<AuthFailure>());
        expect(storage.token, 'tecnico-jwt');
        expect(await repository.currentToken(), isNull);
      });
    }

    test('by a check-status answered after signing out here', () async {
      final gate = Completer<void>();
      remote
        ..checkStatusGate = gate.future
        ..checkStatusResponse = renewed(adminSession, 'renewed-jwt');
      final pending = repository.checkStatus();
      await settle();
      await repository.logOut();
      gate.complete();

      expect(await pending, isA<Failed<UserSession>>());
      expect(storage.token, isNull);
    });

    test('by a login that gets no console access', () async {
      remote.loginResponse = plainUserSession;

      final result = await LogIn(repository: repository)(
        email: 'usuario@example.com',
        password: 'Abc12345',
      );

      expect((result as Failed<UserSession>).failure, isA<ForbiddenFailure>());
      expect(storage.token, 'admin-jwt');
    });
  });

  group('UserSessionBloc', () {
    const detail = 'La asistencia se detuvo.';
    late UserSessionBloc bloc;
    late List<UserSessionState> emitted;

    setUp(() async {
      bloc = UserSessionBloc(
        restoreSession: RestoreSession(repository: repository),
        logOut: LogOut(repository: repository),
        verifySession: VerifySession(repository: repository),
      )..add(UserSessionSignedIn(adminSession));
      await settle();
      emitted = [];
      bloc.stream.listen(emitted.add);
    });

    tearDown(() => bloc.close());

    Future<void> storeChanged() async {
      bloc.add(const UserSessionStoreChanged(detail: detail));
      await settle();
    }

    test('another user signs in: over, saying why, without asking', () async {
      storage.signInFromAnotherTab(technicianSession);
      await storeChanged();

      expect(emitted, [
        const UserSessionUnauthenticated(
          notice: '$kReplacedInAnotherTabNotice $detail',
        ),
      ]);
      expect(remote.checkStatusTokens, isEmpty);
      expect(storage.token, 'tecnico-jwt');
    });

    test('another tab signs out', () async {
      storage.signOutFromAnotherTab();
      await storeChanged();

      expect(emitted, [
        const UserSessionUnauthenticated(
          notice: '$kSignedOutInAnotherTabNotice $detail',
        ),
      ]);
    });

    test('a renewed token is the same session: nothing, not even a request, '
        'or two tabs would renew each other for ever', () async {
      for (final token in ['renewed-1', 'renewed-2', 'renewed-3']) {
        storage.signInFromAnotherTab(renewed(adminSession, token));
        await storeChanged();
      }

      expect(emitted, isEmpty);
      expect(remote.checkStatusTokens, isEmpty);
      expect(storage.token, 'renewed-3');
    });

    test('a request that finds no token of its user says the same', () async {
      // It got there before the notice of the browser did.
      storage.signInFromAnotherTab(technicianSession);
      bloc.add(const UserSessionInvalidated(detail: detail));
      await settle();
      await storeChanged();

      expect(emitted, [
        const UserSessionUnauthenticated(
          notice: '$kReplacedInAnotherTabNotice $detail',
        ),
      ]);
      expect(storage.token, 'tecnico-jwt');
    });

    test('so does a verification', () async {
      storage.signInFromAnotherTab(technicianSession);
      bloc.add(const UserSessionVerificationRequested());
      await settle();

      expect(emitted, [
        const UserSessionUnauthenticated(notice: kReplacedInAnotherTabNotice),
      ]);
      expect(remote.checkStatusTokens, isEmpty);
    });

    test('on the login page nothing is taken over', () async {
      bloc.add(const UserSessionSignOutRequested());
      await settle();
      emitted.clear();

      storage.signInFromAnotherTab(technicianSession);
      await storeChanged();

      expect(emitted, isEmpty);
      expect(storage.token, 'tecnico-jwt');
    });

    test('a role lost is another screen; the same roles are not', () async {
      remote.checkStatusResponse = renewed(adminSession, 'renewed-jwt');
      bloc.add(const UserSessionVerificationRequested());
      await settle();
      expect(emitted, isEmpty);

      final demoted = buildUser(roles: const [UserRole.tecnico]);
      remote.checkStatusResponse = buildSession(user: demoted);
      bloc.add(const UserSessionVerificationRequested());
      await settle();

      expect((emitted.single as UserSessionAuthenticated).user, demoted);
    });
  });

  test('leavesSessionBehind', () {
    UserSessionState shown(List<UserRole> roles, {String id = 'a'}) =>
        UserSessionAuthenticated(
          buildSession(
            user: buildUser(id: id, roles: roles),
          ),
        );
    const admin = [UserRole.admin];
    const both = [UserRole.tecnico, UserRole.admin];

    expect(leavesSessionBehind(shown(both), shown(admin)), isTrue);
    expect(leavesSessionBehind(shown(admin), shown(admin, id: 'b')), isTrue);
    expect(
      leavesSessionBehind(shown(admin), const UserSessionUnauthenticated()),
      isTrue,
    );
    expect(leavesSessionBehind(shown(admin), shown(both)), isFalse);
    expect(leavesSessionBehind(shown(admin), shown(admin)), isFalse);
    expect(
      leavesSessionBehind(const UserSessionUnauthenticated(), shown(admin)),
      isFalse,
    );
  });
}
