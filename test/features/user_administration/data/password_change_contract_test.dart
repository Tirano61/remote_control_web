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

/// WEB Prompt 43: `PATCH /auth/users/:id/password` exactly as
/// `docs/backend/ENDPOINTS.md` documents it.
void main() {
  const newPassword = 'NuevaClave-2026';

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
          // The wrapper of the application, so that what it reports is seen.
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

  Future<Result<void>> change(
    UserAdministrationRepositoryImpl repository, {
    bool isOwnAccount = false,
  }) => repository.changeUserPassword(
    id: anaId,
    newPassword: newPassword,
    isOwnAccount: isOwnAccount,
  );

  group('the request', () {
    test(
      'PATCH /auth/users/:id/password with newPassword and nothing else',
      () async {
        final t = build();

        await change(t.repository);

        final sent = t.adapter.captured!;
        expect(sent.method, 'PATCH');
        expect(sent.uri.path, '/auth/users/$anaId/password');
        expect(sent.uri.queryParameters, isEmpty);
        expect(sent.headers['Authorization'], 'Bearer admin-jwt');
        // Not the confirmation, not the password of the administrator, not the
        // previous one of the account: the backend answers 400 to any of them.
        expect(jsonDecode(t.adapter.capturedBody!), {
          'newPassword': newPassword,
        });
      },
    );

    test('the password is sent exactly as typed', () async {
      final t = build();

      await t.repository.changeUserPassword(
        id: anaId,
        newPassword: ' Con espacios 2026 ',
        isOwnAccount: false,
      );

      expect(
        jsonDecode(t.adapter.capturedBody!)['newPassword'],
        ' Con espacios 2026 ',
      );
    });

    test('without a token of this user nothing is sent', () async {
      final t = build()..tokens.token = null;

      final result = await change(t.repository);

      expect((result as Failed<void>).failure, isA<AuthFailure>());
      expect(t.adapter.callCount, 0);
    });
  });

  group('204', () {
    test('with no body is a success', () async {
      final t = build();

      expect(await change(t.repository), const Success<void>(null));
    });

    test('a body, if anything in between adds one, is not read', () async {
      final t = build(body: '{"token":"not-for-this-console"}');

      expect(await change(t.repository), const Success<void>(null));
      expect(await t.tokens.currentToken(), 'admin-jwt');
    });

    test(
      'another account: the token of the administrator stays good',
      () async {
        final t = build();

        await change(t.repository);

        expect(t.tokens.rejected, isEmpty);
      },
    );

    test('the own account: the token that sent it is refused from now on, '
        'and only that one', () async {
      final t = build();

      await change(t.repository, isOwnAccount: true);

      expect(t.tokens.rejected, ['admin-jwt']);
    });
  });

  group('errors', () {
    Future<Failure> failureOf(
      int statusCode, {
      Map<String, Object?> extra = const {},
      bool isOwnAccount = false,
      InMemoryUserTokenProvider? tokens,
    }) async {
      final t = build(
        statusCode: statusCode,
        body: jsonEncode({
          'statusCode': statusCode,
          'message': ['internal detail of the backend'],
          ...extra,
        }),
      );
      final result = await change(t.repository, isOwnAccount: isOwnAccount);
      tokens?.rejected.addAll(t.tokens.rejected);
      return (result as Failed<void>).failure;
    }

    test('400: the rules of the password, and nothing changed', () async {
      final failure = await failureOf(400);

      expect(failure, isA<ValidationFailure>());
      expect(failure.message, contains('contraseña nueva'));
      expect(failure.leavesOutcomeUnknown, isFalse);
    });

    test('401 is the end of the session, as on every endpoint', () async {
      final reported = InMemoryUserTokenProvider();
      final failure = await failureOf(401, tokens: reported);

      expect(failure, isA<AuthFailure>());
      expect(reported.rejected, ['admin-jwt']);
    });

    test('403 and 404', () async {
      expect(await failureOf(403), isA<ForbiddenFailure>());
      final notFound = await failureOf(404);
      expect(notFound, isA<NotFoundFailure>());
      expect(notFound.message, 'La cuenta ya no existe en el servidor.');
    });

    test('429 AUTH_RATE_LIMITED says how long to wait', () async {
      final failure = await failureOf(
        429,
        extra: {
          'code': 'AUTH_RATE_LIMITED',
          'error': 'Too Many Requests',
          'retryAfterSeconds': 6,
        },
      );

      expect(failure, isA<PasswordChangeRateLimitedFailure>());
      expect(
        (failure as PasswordChangeRateLimitedFailure).retryAfter,
        const Duration(seconds: 6),
      );
      expect(failure.message, contains('6 segundos'));
      // Nothing was applied, and asking again at once is pointless.
      expect(failure.leavesOutcomeUnknown, isFalse);
      expect(failure.callsForReload, isFalse);
    });

    test(
      'a 429 without the code is the reverse proxy: no wait to tell',
      () async {
        final failure = await failureOf(429);

        expect(failure, isA<TooManyRequestsFailure>());
        expect(failure, isNot(isA<PasswordChangeRateLimitedFailure>()));
      },
    );

    test('500 USER_REVOCATION_INCOMPLETE: the password IS changed', () async {
      final failure = await failureOf(
        500,
        extra: {'code': 'USER_REVOCATION_INCOMPLETE'},
      );

      expect(failure, isA<UserRevocationIncompleteFailure>());
      expect(failure.message, contains('quedó guardada'));
      expect(failure.message, contains('Repite el cambio'));
    });

    test('500 USER_REVOCATION_INCOMPLETE of the own account: its token is '
        'refused already', () async {
      final reported = InMemoryUserTokenProvider();
      await failureOf(
        500,
        extra: {'code': 'USER_REVOCATION_INCOMPLETE'},
        isOwnAccount: true,
        tokens: reported,
      );

      expect(reported.rejected, ['admin-jwt']);
    });

    test(
      'a 500 without a code cannot be told from a proxy: not known',
      () async {
        final failure = await failureOf(500);

        expect(failure, isA<ServerFailure>());
        expect(failure, isNot(isA<UserRevocationIncompleteFailure>()));
        expect(failure.leavesOutcomeUnknown, isTrue);
      },
    );

    test('no text of the backend reaches the user', () async {
      for (final status in [400, 401, 403, 404, 429, 500]) {
        expect(
          (await failureOf(status)).message,
          isNot(contains('internal detail')),
        );
      }
    });

    test('a failure of the own account other than the revocation leaves the '
        'token alone', () async {
      for (final status in [400, 403, 404, 429, 500]) {
        final reported = InMemoryUserTokenProvider();
        await failureOf(status, isOwnAccount: true, tokens: reported);
        expect(reported.rejected, isEmpty, reason: '$status');
      }
    });
  });

  group('the answer is lost', () {
    for (final type in [
      DioExceptionType.connectionError,
      DioExceptionType.receiveTimeout,
    ]) {
      test('${type.name}: sent once, and the outcome is unknown', () async {
        final adapter = _LosingAdapter(type);
        final tokens = InMemoryUserTokenProvider('admin-jwt');
        final repository = UserAdministrationRepositoryImpl(
          remoteDataSource: UserAdministrationRemoteDataSourceImpl(
            apiClient: DioApiClient(
              config: const AppConfig(backendBaseUrl: 'http://localhost:3000'),
              dio: Dio()..httpClientAdapter = adapter,
            ),
          ),
          tokenProvider: tokens,
        );

        final result = await change(repository, isOwnAccount: true);

        final failure = (result as Failed<void>).failure;
        expect(failure, isA<NetworkFailure>());
        expect(failure.leavesOutcomeUnknown, isTrue);
        expect(adapter.callCount, 1);
        // Whether the change happened is not known: the token is not given up.
        expect(tokens.rejected, isEmpty);
      });
    }
  });
}

/// Reads the request, as a server that applies it would, and loses the answer.
class _LosingAdapter implements HttpClientAdapter {
  _LosingAdapter(this.type);

  final DioExceptionType type;
  int callCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    callCount++;
    await requestStream?.toList();
    throw DioException(requestOptions: options, type: type);
  }

  @override
  void close({bool force = false}) {}
}
