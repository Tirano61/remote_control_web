import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:remote_control_web/features/auth/domain/usecases/log_in.dart';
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

/// WEB Prompt 28: the console doubts the session — the server closed its
/// socket — and `GET /auth/check-status` decides. Only a `401` or an account
/// no longer allowed in the console ends it.
void main() {
  const revokedNotice = 'Revocada.';

  late FakeAuthRemoteDataSource remote;
  late InMemoryUserTokenStorage storage;
  late AuthRepositoryImpl repository;

  setUp(() {
    remote = FakeAuthRemoteDataSource();
    storage = InMemoryUserTokenStorage()..token = 'tecnico-jwt';
    repository = AuthRepositoryImpl(
      remoteDataSource: remote,
      tokenStorage: storage,
    );
  });

  group('VerifySession', () {
    VerifySession verify() => VerifySession(repository: repository);

    test(
      '200 with console access: still valid, renewed token stored',
      () async {
        remote.checkStatusResponse = technicianSession;

        final outcome = await verify()();

        expect(outcome, isA<SessionStillValid>());
        expect(storage.token, 'tecnico-jwt');
      },
    );

    test('401: revoked, and the token is dropped', () async {
      remote.checkStatusError = unauthorized;

      final outcome = await verify()();

      expect(outcome, isA<SessionRevoked>());
      expect(
        (outcome as SessionRevoked).reason,
        SessionRevocationReason.tokenRejected,
      );
      expect(storage.token, isNull);
    });

    test('200 without a console role: revoked, token dropped', () async {
      remote.checkStatusResponse = plainUserSession;

      final outcome = await verify()();

      expect(
        (outcome as SessionRevoked).reason,
        SessionRevocationReason.accessWithdrawn,
      );
      expect(storage.token, isNull);
    });

    final undecided = {
      'a 403': forbidden,
      'a 503': serviceUnavailable,
      'a 500': serverError,
      'a timeout or an unreachable backend': networkDown,
    };
    undecided.forEach((label, error) {
      test('$label decides nothing, and the token is kept', () async {
        remote.checkStatusError = error;

        final outcome = await verify()();

        expect(outcome, isA<SessionUnverified>());
        expect(storage.token, 'tecnico-jwt');
      });
    });

    test('an answer about an older token never touches a newer one', () async {
      final gate = Completer<void>();
      remote
        ..checkStatusGate = gate.future
        ..checkStatusResponse = technicianSession;

      final newerLogin = buildSession(
        user: technicianSession.user,
        token: 'newer-login-jwt',
      );
      await repository.keepSession(technicianSession);
      final pending = verify()();
      await settle();
      storage.signInFromAnotherTab(newerLogin);
      gate.complete();

      expect(await pending, isA<SessionStillValid>());
      expect(storage.token, 'newer-login-jwt');

      final rejected = Completer<void>();
      remote
        ..checkStatusGate = rejected.future
        ..checkStatusError = unauthorized;
      storage.token = 'old-jwt';
      final pendingRejection = verify()();
      await settle();
      storage.signInFromAnotherTab(newerLogin);
      rejected.complete();

      expect(await pendingRejection, isA<SessionRevoked>());
      expect(storage.token, 'newer-login-jwt');
    });

    test('no stored token any more: revoked without asking', () async {
      storage.token = null;

      final outcome = await verify()();

      expect(
        (outcome as SessionRevoked).reason,
        SessionRevocationReason.noStoredToken,
      );
      expect(remote.checkStatusTokens, isEmpty);
    });
  });

  group('UserSessionBloc verification', () {
    late UserSessionBloc bloc;

    setUp(() async {
      bloc = UserSessionBloc(
        restoreSession: RestoreSession(repository: repository),
        logOut: LogOut(repository: repository),
        verifySession: VerifySession(repository: repository),
      )..add(UserSessionSignedIn(technicianSession));
      await settle();
    });

    tearDown(() => bloc.close());

    test('401 ends the session with the notice the console composed', () async {
      remote.checkStatusError = unauthorized;

      bloc.add(
        const UserSessionVerificationRequested(noticeIfRevoked: revokedNotice),
      );
      await settle();

      expect(
        bloc.state,
        const UserSessionUnauthenticated(notice: revokedNotice),
      );
      expect(storage.token, isNull);
    });

    test('an account without console access ends with that reason', () async {
      remote.checkStatusResponse = plainUserSession;

      bloc.add(
        const UserSessionVerificationRequested(noticeIfRevoked: revokedNotice),
      );
      await settle();

      expect(
        bloc.state,
        const UserSessionUnauthenticated(
          notice: kTechnicianConsoleAccessDeniedMessage,
        ),
      );
    });

    for (final error in [forbidden, serviceUnavailable, networkDown]) {
      test('$error keeps the session as it is', () async {
        remote.checkStatusError = error;
        final before = bloc.state;
        final emitted = <UserSessionState>[];
        final subscription = bloc.stream.listen(emitted.add);

        bloc.add(const UserSessionVerificationRequested());
        await settle();

        expect(bloc.state, before);
        expect(emitted, isEmpty);
        expect(storage.token, 'tecnico-jwt');
        await subscription.cancel();
      });
    }

    test('a confirmed session emits nothing', () async {
      remote.checkStatusResponse = technicianSession;
      final emitted = <UserSessionState>[];
      final subscription = bloc.stream.listen(emitted.add);

      bloc.add(const UserSessionVerificationRequested());
      await settle();

      expect(emitted, isEmpty);
      expect(bloc.state, isA<UserSessionAuthenticated>());
      await subscription.cancel();
    });

    test('while REST takes its time the session stays, and a burst of '
        'doubts costs one request', () async {
      final gate = Completer<void>();
      remote
        ..checkStatusGate = gate.future
        ..checkStatusError = unauthorized;

      bloc
        ..add(const UserSessionVerificationRequested())
        ..add(const UserSessionVerificationRequested())
        ..add(const UserSessionVerificationRequested());
      await settle();
      expect(bloc.state, isA<UserSessionAuthenticated>());
      expect(remote.checkStatusTokens, hasLength(1));

      gate.complete();
      await settle();
      expect(bloc.state, isA<UserSessionUnauthenticated>());
    });

    test(
      'an answer about a session that was signed out meanwhile is dropped',
      () async {
        final gate = Completer<void>();
        remote
          ..checkStatusGate = gate.future
          ..checkStatusError = unauthorized;
        bloc.add(const UserSessionVerificationRequested());
        await settle();

        // Signed out, and in again with a new login, before the answer.
        bloc.add(const UserSessionSignOutRequested());
        await settle();
        storage.token = 'new-jwt';
        bloc.add(UserSessionSignedIn(technicianSession));
        await settle();

        gate.complete();
        await settle();
        expect(bloc.state, isA<UserSessionAuthenticated>());
        expect(storage.token, isNot(isNull));
      },
    );

    test('nothing is asked without a session', () async {
      bloc.add(const UserSessionSignOutRequested());
      await settle();
      remote.checkStatusTokens.clear();

      bloc.add(const UserSessionVerificationRequested());
      await settle();

      expect(remote.checkStatusTokens, isEmpty);
    });
  });
}
