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
import 'package:remote_control_web/features/device_administration/data/datasources/device_administration_remote_data_source.dart';
import 'package:remote_control_web/features/device_administration/data/repositories/device_administration_repository_impl.dart';
import 'package:remote_control_web/features/device_administration/domain/failures/device_administration_failures.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/device_administration_test_doubles.dart';
import '../../../support/recording_api.dart';

/// `DELETE /devices/:id` exactly as `docs/backend/ENDPOINTS.md` documents it,
/// through the client and the wrapper of the application.
void main() {
  const id = createdDeviceId;

  ({
    DeviceAdministrationRepositoryImpl repository,
    RecordingAdapter adapter,
    InMemoryUserTokenProvider tokens,
  })
  build({int statusCode = 204, String body = ''}) {
    final api = buildRecordingClient(statusCode: statusCode, body: body);
    final tokens = InMemoryUserTokenProvider('admin-jwt');
    return (
      repository: DeviceAdministrationRepositoryImpl(
        remoteDataSource: DeviceAdministrationRemoteDataSourceImpl(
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
    test('DELETE /devices/:id with the User JWT and nothing else', () async {
      final t = build();

      await t.repository.deleteDevice(id: id);

      final sent = t.adapter.captured!;
      expect(sent.method, 'DELETE');
      expect(sent.uri.path, '/devices/$id');
      expect(sent.uri.queryParameters, isEmpty);
      expect(sent.headers['Authorization'], 'Bearer admin-jwt');
      expect(t.adapter.capturedBody ?? '', isEmpty);
      expect(t.adapter.callCount, 1);
    });

    test('without a token of this user nothing is sent', () async {
      final t = build()..tokens.token = null;

      final result = await t.repository.deleteDevice(id: id);

      expect((result as Failed<void>).failure, isA<AuthFailure>());
      expect(t.adapter.callCount, 0);
    });
  });

  group('204', () {
    test('with no body is a success', () async {
      expect(
        await build().repository.deleteDevice(id: id),
        const Success<void>(null),
      );
    });

    test('a body, if anything in between adds one, is not read', () async {
      final t = build(body: '{"anything":"else"}');

      expect(
        await t.repository.deleteDevice(id: id),
        const Success<void>(null),
      );
      expect(t.tokens.rejected, isEmpty);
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
      final result = await t.repository.deleteDevice(id: id);
      tokens?.rejected.addAll(t.tokens.rejected);
      return (result as Failed<void>).failure;
    }

    test('400: a malformed id, nothing changed', () async {
      final failure = await failureOf(400);

      expect(failure, isA<ValidationFailure>());
      expect(failure.message, contains('no lo eliminó'));
      expect(failure.leavesOutcomeUnknown, isFalse);
    });

    test('401 is the end of the session, and says which token', () async {
      final reported = InMemoryUserTokenProvider();

      expect(await failureOf(401, tokens: reported), isA<AuthFailure>());
      expect(reported.rejected, ['admin-jwt']);
    });

    test('403: not authorized, the session goes on', () async {
      final failure = await failureOf(403);

      expect(failure, isA<ForbiddenFailure>());
      expect(failure.callsForReload, isTrue);
    });

    test('404 DEVICE_NOT_FOUND: somebody else deleted it', () async {
      final failure = await failureOf(404, code: 'DEVICE_NOT_FOUND');

      expect(failure, kDeviceAlreadyDeleted);
      expect(failure.message, contains('otro administrador'));
      expect(failure.leavesOutcomeUnknown, isFalse);
      expect(failure.callsForReload, isTrue);
    });

    test('a 404 without the code is still a 404', () async {
      expect(await failureOf(404), isA<NotFoundFailure>());
    });

    test('409 DEVICE_ACTIVE_ASSISTANCE: nothing applied, and why', () async {
      final failure = await failureOf(409, code: 'DEVICE_ACTIVE_ASSISTANCE');

      expect(failure, isA<DeviceActiveAssistanceFailure>());
      expect(failure, isA<ConflictFailure>());
      expect(failure.message, contains('asistencia remota en curso'));
      expect(failure.leavesOutcomeUnknown, isFalse);
      expect(failure.callsForReload, isTrue);
    });

    test('a 409 without the code is not taken for an assistance', () async {
      final failure = await failureOf(409);

      expect(failure, isA<ConflictFailure>());
      expect(failure, isNot(isA<DeviceActiveAssistanceFailure>()));
    });

    test('429 without a code: the reverse proxy, nothing applied', () async {
      final failure = await failureOf(429);

      expect(failure, isA<TooManyRequestsFailure>());
      expect(failure.leavesOutcomeUnknown, isFalse);
      expect(failure.callsForReload, isFalse);
    });

    test('500 DEVICE_REVOCATION_INCOMPLETE: it IS deleted', () async {
      final failure = await failureOf(
        500,
        code: 'DEVICE_REVOCATION_INCOMPLETE',
      );

      expect(failure, isA<DeviceRevocationIncompleteFailure>());
      expect(failure, isA<RevocationIncompleteFailure>());
      expect(failure.message, contains('quedó eliminado'));
      expect(failure.message, contains('Repite la eliminación'));
      // Known: it was applied. Only the revocation is left.
      expect(failure.leavesOutcomeUnknown, isFalse);
      expect(failure.callsForReload, isTrue);
    });

    test(
      'a 500 without a code cannot be told from a proxy: not known',
      () async {
        final failure = await failureOf(500);

        expect(failure, isA<ServerFailure>());
        expect(failure, isNot(isA<RevocationIncompleteFailure>()));
        expect(failure.leavesOutcomeUnknown, isTrue);
      },
    );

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

  group('the answer is lost', () {
    for (final type in [
      DioExceptionType.connectionError,
      DioExceptionType.receiveTimeout,
    ]) {
      test('${type.name}: sent once, and the outcome is unknown', () async {
        final adapter = _LosingAdapter(type);
        final tokens = InMemoryUserTokenProvider('admin-jwt');
        final repository = DeviceAdministrationRepositoryImpl(
          remoteDataSource: DeviceAdministrationRemoteDataSourceImpl(
            apiClient: DioApiClient(
              config: const AppConfig(backendBaseUrl: 'http://localhost:3000'),
              dio: Dio()..httpClientAdapter = adapter,
            ),
          ),
          tokenProvider: tokens,
        );

        final result = await repository.deleteDevice(id: id);

        final failure = (result as Failed<void>).failure;
        expect(failure, isA<NetworkFailure>());
        expect(failure.leavesOutcomeUnknown, isTrue);
        expect(adapter.callCount, 1);
        expect(tokens.rejected, isEmpty);
      });
    }
  });
}

/// Takes the request, as a server that applies it would, and loses the answer.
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
