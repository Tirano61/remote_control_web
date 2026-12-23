import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/operation_outcome.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/core/network/dio_api_client.dart';
import 'package:remote_control_web/core/network/rejected_token_reporter.dart';
import 'package:remote_control_web/features/user_administration/data/datasources/user_administration_remote_data_source.dart';
import 'package:remote_control_web/features/user_administration/data/repositories/user_administration_repository_impl.dart';
import 'package:remote_control_web/features/user_administration/domain/failures/user_administration_failures.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/recording_api.dart';
import '../../../support/user_administration_test_doubles.dart';

/// `DELETE /auth/users/:id` exactly as `docs/backend/ENDPOINTS.md` documents it,
/// through the client and the wrapper of the application.
void main() {
  ({
    UserAdministrationRepositoryImpl repository,
    RecordingAdapter adapter,
    InMemoryUserTokenProvider tokens,
  })
  build({int statusCode = 204, String body = ''}) {
    final api = buildRecordingClient(statusCode: statusCode, body: body);
    final tokens = InMemoryUserTokenProvider('admin-jwt');
    return (
      repository: UserAdministrationRepositoryImpl(
        remoteDataSource: UserAdministrationRemoteDataSourceImpl(
          apiClient: RejectedTokenReporter(
            client: api.client,
            onTokenRejected: tokens.tokenRejected,
          ),
        ),
        tokenProvider: tokens,
      ),
      adapter: api.adapter,
      tokens: tokens,
    );
  }

  group('the request', () {
    test('DELETE /auth/users/:id with the User JWT and nothing else: the '
        'administrator who deletes is the owner of the token', () async {
      final t = build();

      await t.repository.deleteUser(id: anaId);

      final sent = t.adapter.captured!;
      expect(sent.method, 'DELETE');
      expect(sent.uri.path, '/auth/users/$anaId');
      expect(sent.uri.queryParameters, isEmpty);
      expect(sent.headers['Authorization'], 'Bearer admin-jwt');
      expect(t.adapter.capturedBody ?? '', isEmpty);
      expect(t.adapter.callCount, 1);
    });

    test('without a token of this user nothing is sent', () async {
      final t = build()..tokens.token = null;

      final result = await t.repository.deleteUser(id: anaId);

      expect((result as Failed<void>).failure, isA<AuthFailure>());
      expect(t.adapter.callCount, 0);
    });
  });

  group('204', () {
    test('with no body is a success, and the token of the administrator '
        'stays good', () async {
      final t = build();

      expect(
        await t.repository.deleteUser(id: anaId),
        const Success<void>(null),
      );
      expect(t.tokens.rejected, isEmpty);
      expect(await t.tokens.currentToken(), 'admin-jwt');
    });

    test('a body, if anything in between adds one, is not read', () async {
      final t = build(body: '{"token":"not-for-this-console"}');

      expect(
        await t.repository.deleteUser(id: anaId),
        const Success<void>(null),
      );
      expect(await t.tokens.currentToken(), 'admin-jwt');
    });
  });

  group('errors', () {
    Future<Failure> failureOf(
      int statusCode, {
      String? code,
      InMemoryUserTokenProvider? tokens,
    }) async {
      final t = build(
        statusCode: statusCode,
        body: jsonEncode({
          'statusCode': statusCode,
          'code': ?code,
          'message': 'internal detail of the backend',
        }),
      );
      final result = await t.repository.deleteUser(id: anaId);
      tokens?.rejected.addAll(t.tokens.rejected);
      return (result as Failed<void>).failure;
    }

    test('400: a malformed id, nothing changed', () async {
      final failure = await failureOf(400);

      expect(failure, isA<ValidationFailure>());
      expect(failure.message, contains('no la eliminó'));
    });

    test('401: the session is over — also when this administrator was '
        'deleted meanwhile', () async {
      final reported = InMemoryUserTokenProvider();

      expect(await failureOf(401, tokens: reported), isA<AuthFailure>());
      expect(reported.rejected, ['admin-jwt']);
    });

    test('403: not authorized', () async {
      expect(await failureOf(403), isA<ForbiddenFailure>());
    });

    test('404 USER_NOT_FOUND: somebody else deleted it', () async {
      final failure = await failureOf(404, code: 'USER_NOT_FOUND');

      expect(failure, kUserAlreadyDeleted);
      expect(failure.message, contains('otro administrador'));
      expect(failure.callsForReload, isTrue);
    });

    test('409 USER_SELF_DELETION: the own account, nothing changed', () async {
      final failure = await failureOf(409, code: 'USER_SELF_DELETION');

      expect(failure, isA<ConflictFailure>());
      expect(failure.message, contains('tu propia cuenta'));
      expect(failure.leavesOutcomeUnknown, isFalse);
    });

    test(
      '409 LAST_ACTIVE_ADMIN: an active administrator always remains',
      () async {
        final failure = await failureOf(409, code: 'LAST_ACTIVE_ADMIN');

        expect(failure, isA<UserDeletionProtectedFailure>());
        expect(failure.message, contains('al menos un administrador activo'));
        expect(failure.message, contains('No cambió nada'));
        expect(failure.leavesOutcomeUnknown, isFalse);
      },
    );

    test('409 LAST_USER: an account always remains', () async {
      final failure = await failureOf(409, code: 'LAST_USER');

      expect(failure, isA<UserDeletionProtectedFailure>());
      expect(failure.message, contains('al menos una cuenta'));
    });

    test('a 409 without a code is a plain conflict', () async {
      final failure = await failureOf(409);

      expect(failure, isA<ConflictFailure>());
      expect(failure, isNot(isA<UserDeletionProtectedFailure>()));
    });

    test('429 without a code: the reverse proxy, nothing applied', () async {
      final failure = await failureOf(429);

      expect(failure, isA<TooManyRequestsFailure>());
      expect(failure.callsForReload, isFalse);
    });

    test('500 USER_REVOCATION_INCOMPLETE: the account IS deleted', () async {
      final reported = InMemoryUserTokenProvider();
      final failure = await failureOf(
        500,
        code: 'USER_REVOCATION_INCOMPLETE',
        tokens: reported,
      );

      expect(failure, isA<UserRevocationIncompleteFailure>());
      expect(failure, isA<RevocationIncompleteFailure>());
      expect(failure.message, contains('quedó eliminada'));
      expect(failure.message, contains('Repite la eliminación'));
      expect(failure.leavesOutcomeUnknown, isFalse);
      // Never the own account: the token of the administrator is not touched.
      expect(reported.rejected, isEmpty);
    });

    test('a 500 without a code: not known', () async {
      final failure = await failureOf(500);

      expect(failure, isNot(isA<RevocationIncompleteFailure>()));
      expect(failure.leavesOutcomeUnknown, isTrue);
    });

    test('no text of the backend reaches the user', () async {
      for (final status in [400, 401, 403, 404, 409, 429, 500]) {
        expect(
          (await failureOf(status)).message,
          isNot(contains('internal detail')),
          reason: '$status',
        );
      }
    });
  });

  test('the answer is lost: sent once, and the outcome is unknown', () async {
    final adapter = _LosingAdapter();
    final repository = UserAdministrationRepositoryImpl(
      remoteDataSource: UserAdministrationRemoteDataSourceImpl(
        apiClient: DioApiClient(
          config: const AppConfig(backendBaseUrl: 'http://localhost:3000'),
          dio: Dio()..httpClientAdapter = adapter,
        ),
      ),
      tokenProvider: InMemoryUserTokenProvider('admin-jwt'),
    );

    final result = await repository.deleteUser(id: anaId);

    final failure = (result as Failed<void>).failure;
    expect(failure, isA<NetworkFailure>());
    expect(failure.leavesOutcomeUnknown, isTrue);
    expect(adapter.callCount, 1);
  });
}

/// Takes the request, as a server that applies it would, and loses the answer.
class _LosingAdapter implements HttpClientAdapter {
  int callCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    callCount++;
    await requestStream?.toList();
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
    );
  }

  @override
  void close({bool force = false}) {}
}
