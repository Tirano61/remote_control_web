import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/core/network/rejected_token_reporter.dart';
import 'package:remote_control_web/features/device_applications/data/datasources/device_applications_remote_data_source.dart';
import 'package:remote_control_web/features/device_applications/data/repositories/device_applications_repository_impl.dart';
import 'package:remote_control_web/features/device_applications/domain/entities/device_application_inventory.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/recording_api.dart';

/// `GET /devices/:id/applications` exactly as `docs/backend/ENDPOINTS.md`
/// documents it, through the client of the application.
void main() {
  ({
    DeviceApplicationsRepositoryImpl repository,
    RecordingAdapter adapter,
    InMemoryUserTokenProvider tokens,
  })
  build(Object? body, {int statusCode = 200}) {
    final api = buildRecordingClient(
      statusCode: statusCode,
      body: jsonEncode(body),
    );
    final tokens = InMemoryUserTokenProvider();
    return (
      repository: DeviceApplicationsRepositoryImpl(
        remoteDataSource: DeviceApplicationsRemoteDataSourceImpl(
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

  Map<String, Object?> application(
    String name,
    Object? state, {
    Object? versionName,
    Object? versionCode,
  }) => {
    'name': name,
    'state': state,
    'versionName': versionName,
    'versionCode': versionCode,
  };

  Map<String, Object?> reported(List<Object?> applications) => {
    'status': 'REPORTED',
    'reportedAt': '2026-12-23T15:04:12.345Z',
    'applications': applications,
  };

  Future<DeviceApplicationInventory> read(Object? body) async {
    final result = await build(
      body,
    ).repository.loadInventory(deviceId: deviceId);
    return (result as Success<DeviceApplicationInventory>).value;
  }

  Future<Failure> failureOf(Object? body, {int statusCode = 200}) async {
    final result = await build(
      body,
      statusCode: statusCode,
    ).repository.loadInventory(deviceId: deviceId);
    return (result as Failed<DeviceApplicationInventory>).failure;
  }

  group('the request', () {
    test('is a GET with the User JWT and nothing else', () async {
      final t = build(reported([]));

      await t.repository.loadInventory(deviceId: deviceId);

      final sent = t.adapter.captured!;
      expect(sent.method, 'GET');
      expect(sent.uri.path, '/devices/$deviceId/applications');
      expect(sent.uri.queryParameters, isEmpty);
      expect(sent.headers['Authorization'], 'Bearer user-jwt');
      expect(t.adapter.capturedBody ?? '', isEmpty);
    });

    test('is not sent without a session', () async {
      final t = build(reported([]))..tokens.token = null;

      final result = await t.repository.loadInventory(deviceId: deviceId);

      expect(
        (result as Failed<DeviceApplicationInventory>).failure,
        isA<AuthFailure>(),
      );
      expect(t.adapter.callCount, 0);
    });
  });

  group('the answer', () {
    test('REPORTED: the three states, their versions and the date', () async {
      final inventory = await read(
        reported([
          application('H1', 'UNKNOWN'),
          application('Jaguar', 'NOT_DETECTED'),
          application(
            'Jaguar BT',
            'INSTALLED',
            versionName: '3.4.1',
            versionCode: '18',
          ),
        ]),
      );

      expect(inventory.hasReported, isTrue);
      expect(inventory.reportedAt, DateTime.utc(2026, 12, 23, 15, 4, 12, 345));
      expect(inventory.unknown.single.name, 'H1');
      expect(inventory.notDetected.single.name, 'Jaguar');
      expect(
        inventory.installed.single,
        const DeviceApplication(
          name: 'Jaguar BT',
          state: DeviceApplicationState.installed,
          versionName: '3.4.1',
          versionCode: '18',
        ),
      );
    });

    test('NEVER_REPORTED is not an empty inventory', () async {
      final inventory = await read({
        'status': 'NEVER_REPORTED',
        'reportedAt': null,
        'applications': [application('H1', 'UNKNOWN')],
      });

      expect(inventory.hasReported, isFalse);
      expect(inventory, isNot(await read(reported([]))));
    });

    test('a state this console does not know is no information', () async {
      for (final state in ['UNINSTALLING', '', 7, null]) {
        final inventory = await read(reported([application('H1', state)]));
        expect(inventory.unknown, hasLength(1), reason: '$state');
        expect(inventory.notDetected, isEmpty);
      }
    });

    test('a version out of contract is not known', () async {
      for (final (name, code) in [
        (null, null),
        (3.4, 18),
        ('', ''),
        ('  ', '1.8'),
        ('1.0\u202E1', '-1'),
        ('1' * 65, '1' * 20),
      ]) {
        final application_ = (await read(
          reported([
            application(
              'H1',
              'INSTALLED',
              versionName: name,
              versionCode: code,
            ),
          ]),
        )).installed.single;
        expect(application_.versionName, isNull, reason: '$name');
        expect(application_.versionCode, isNull, reason: '$code');
      }
    });

    test('a version without the application installed is dropped', () async {
      final inventory = await read(
        reported([application('H1', 'NOT_DETECTED', versionName: '1.0')]),
      );
      expect(inventory.notDetected.single.versionName, isNull);
    });

    test('what would have to be guessed makes it unreadable', () async {
      for (final body in <Object?>[
        <String, Object?>{},
        {'status': 'REPORTED', 'reportedAt': null, 'applications': <Object>[]},
        {'status': 'REPORTED', 'reportedAt': 'x', 'applications': <Object>[]},
        {'status': 'OTHER', 'reportedAt': null, 'applications': <Object>[]},
        {'status': 'NEVER_REPORTED', 'reportedAt': null},
        reported(['H1']),
        reported([application(' ', 'INSTALLED')]),
      ]) {
        expect(
          await failureOf(body),
          isA<UnexpectedFailure>(),
          reason: '$body',
        );
      }
    });
  });

  group('errors', () {
    test('each status is its own failure', () async {
      final expected = <int, TypeMatcher<Failure>>{
        400: isA<ValidationFailure>(),
        401: isA<AuthFailure>(),
        403: isA<ForbiddenFailure>(),
        404: isA<NotFoundFailure>(),
        429: isA<ServerFailure>(),
        500: isA<ServerFailure>(),
        502: isA<ServerFailure>(),
      };
      for (final MapEntry(key: status, value: matcher) in expected.entries) {
        expect(
          await failureOf({
            'statusCode': status,
            'message': 'SELECT secret',
          }, statusCode: status),
          matcher.having(
            (failure) => failure.message,
            'message',
            isNot(contains('SELECT')),
          ),
          reason: '$status',
        );
      }
    });

    test('only a 401 rejects the token', () async {
      for (final status in [400, 403, 404, 500]) {
        final t = build({}, statusCode: status);
        await t.repository.loadInventory(deviceId: deviceId);
        expect(t.tokens.rejected, isEmpty, reason: '$status');
      }
      final t = build({}, statusCode: 401);
      await t.repository.loadInventory(deviceId: deviceId);
      expect(t.tokens.rejected, ['user-jwt']);
    });
  });
}
