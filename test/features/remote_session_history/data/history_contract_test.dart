import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/core/network/dio_api_client.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_ended_by.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/remote_session_history/data/datasources/remote_session_history_remote_data_source.dart';
import 'package:remote_control_web/features/remote_session_history/data/repositories/remote_session_history_repository_impl.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_page.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_request.dart';
import 'package:remote_control_web/features/remote_session_history/domain/time/local_calendar.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/recording_api.dart';

/// The response example of `GET /remote-sessions/history` in
/// `docs/backend/ENDPOINTS.md`.
const String documentedResponse = '''
{
  "items": [
    {
      "id": "3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10",
      "supportRequestId": "8f14e45f-ceea-4d3c-b4e2-2f4b3c9a1d77",
      "status": "CLOSED",
      "createdAt": "2026-03-11T09:33:41.000Z",
      "connectedAt": "2026-03-11T09:33:58.000Z",
      "endedAt": "2026-03-11T09:51:12.000Z",
      "endedBy": "TECHNICIAN",
      "activeDurationSeconds": 1034,
      "device": {
        "id": "550e8400-e29b-41d4-a716-446655440000",
        "publicId": "384-729-142",
        "name": "Tablet Tolva 01"
      },
      "technician": {
        "id": "7c9e6679-7425-40de-944b-e07fc1f90ae7",
        "name": "Ana Torres"
      }
    }
  ],
  "page": 1,
  "limit": 20,
  "total": 1,
  "totalPages": 1
}
''';

Map<String, dynamic> _item({
  String status = 'CLOSED',
  Object? connectedAt = '2026-03-11T09:33:58.000Z',
  Object? endedAt = '2026-03-11T09:51:12.000Z',
  Object? endedBy = 'DEVICE',
  Object? activeDurationSeconds = 1034,
  Object? deviceName = 'Tablet',
  Object? technician = const {'id': 'tech-id', 'name': 'Ana'},
}) => {
  'id': 'session-id',
  'supportRequestId': 'request-id',
  'status': status,
  'createdAt': '2026-03-11T09:33:41.000Z',
  'connectedAt': connectedAt,
  'endedAt': endedAt,
  'endedBy': endedBy,
  'activeDurationSeconds': activeDurationSeconds,
  'device': {'id': 'device-id', 'publicId': '384-729-142', 'name': deviceName},
  'technician': technician,
};

String _envelope(List<Map<String, dynamic>> items, {int total = 1}) =>
    jsonEncode({
      'items': items,
      'page': 1,
      'limit': 20,
      'total': total,
      'totalPages': total == 0 ? 0 : 1,
    });

/// Fails every request with a Dio transport error of [type].
class _FailingAdapter implements HttpClientAdapter {
  _FailingAdapter(this.type);

  final DioExceptionType type;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => throw DioException(requestOptions: options, type: type);

  @override
  void close({bool force = false}) {}
}

void main() {
  const request = RemoteSessionHistoryRequest(
    page: 1,
    limit: 20,
    status: RemoteSessionStatus.closed,
  );

  ({RemoteSessionHistoryRepositoryImpl repository, RecordingAdapter adapter})
  build({int statusCode = 200, String body = documentedResponse}) {
    final recording = buildRecordingClient(statusCode: statusCode, body: body);
    return (
      repository: RemoteSessionHistoryRepositoryImpl(
        remoteDataSource: RemoteSessionHistoryRemoteDataSourceImpl(
          apiClient: recording.client,
        ),
        tokenProvider: InMemoryUserTokenProvider('user-jwt'),
      ),
      adapter: recording.adapter,
    );
  }

  group('request', () {
    test('GET /remote-sessions/history with the User JWT', () async {
      final setup = build();

      await setup.repository.load(request);

      final captured = setup.adapter.captured!;
      expect(captured.method, 'GET');
      expect(captured.path, '/remote-sessions/history');
      expect(captured.headers['Authorization'], 'Bearer user-jwt');
      expect(setup.adapter.capturedBody, isNull);
    });

    test(
      'defaults: page 1, limit 20, status CLOSED, no other filter',
      () async {
        final setup = build();

        await setup.repository.load(request);

        expect(setup.adapter.captured!.uri.queryParameters, {
          'page': '1',
          'limit': '20',
          'status': 'CLOSED',
        });
      },
    );

    test('every filter travels with its documented name', () async {
      final setup = build();

      await setup.repository.load(
        RemoteSessionHistoryRequest(
          page: 3,
          limit: 50,
          status: RemoteSessionStatus.active,
          deviceId: '550e8400-e29b-41d4-a716-446655440000',
          technicianId: '7c9e6679-7425-40de-944b-e07fc1f90ae7',
          dateFrom: ZonedInstant(
            DateTime.utc(2026, 12, 1, 3),
            const Duration(hours: -3),
          ),
          dateTo: ZonedInstant(
            DateTime.utc(2026, 12, 8, 3),
            const Duration(hours: -3),
          ),
        ),
      );

      expect(setup.adapter.captured!.uri.queryParameters, {
        'page': '3',
        'limit': '50',
        'status': 'ACTIVE',
        'deviceId': '550e8400-e29b-41d4-a716-446655440000',
        'technicianId': '7c9e6679-7425-40de-944b-e07fc1f90ae7',
        'dateFrom': '2026-12-01T00:00:00-03:00',
        'dateTo': '2026-12-08T00:00:00-03:00',
      });
    });

    test('a repeated parameter is never sent (the backend answers 400)', () {
      final query = RemoteSessionHistoryRemoteDataSourceImpl.queryOf(request);
      expect(query.keys.toSet().length, query.length);
    });

    test(
      'no token: no request at all, and an authentication failure',
      () async {
        final recording = buildRecordingClient(body: documentedResponse);
        final repository = RemoteSessionHistoryRepositoryImpl(
          remoteDataSource: RemoteSessionHistoryRemoteDataSourceImpl(
            apiClient: recording.client,
          ),
          tokenProvider: InMemoryUserTokenProvider(null),
        );

        final result = await repository.load(request);

        expect(result, const Failed<RemoteSessionHistoryPage>(AuthFailure()));
        expect(recording.adapter.callCount, 0);
      },
    );
  });

  group('response', () {
    test('the documented example maps field by field', () async {
      final setup = build();

      final result = await setup.repository.load(request);

      final page = (result as Success<RemoteSessionHistoryPage>).value;
      expect(page.page, 1);
      expect(page.limit, 20);
      expect(page.total, 1);
      expect(page.totalPages, 1);
      final entry = page.items.single;
      expect(entry.id, '3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10');
      expect(entry.supportRequestId, '8f14e45f-ceea-4d3c-b4e2-2f4b3c9a1d77');
      expect(entry.status, RemoteSessionStatus.closed);
      expect(entry.createdAt, DateTime.utc(2026, 3, 11, 9, 33, 41));
      expect(entry.connectedAt, DateTime.utc(2026, 3, 11, 9, 33, 58));
      expect(entry.endedAt, DateTime.utc(2026, 3, 11, 9, 51, 12));
      expect(entry.endedBy, RemoteSessionEndedBy.technician);
      expect(entry.activeDurationSeconds, 1034);
      expect(entry.device.id, '550e8400-e29b-41d4-a716-446655440000');
      expect(entry.device.publicId, '384-729-142');
      expect(entry.device.name, 'Tablet Tolva 01');
      expect(entry.technician.id, '7c9e6679-7425-40de-944b-e07fc1f90ae7');
      expect(entry.technician.name, 'Ana Torres');
    });

    test('an empty history', () async {
      final setup = build(body: _envelope(const [], total: 0));

      final page =
          (await setup.repository.load(request)
                  as Success<RemoteSessionHistoryPage>)
              .value;

      expect(page.items, isEmpty);
      expect(page.total, 0);
      expect(page.totalPages, 0);
    });

    test('documented nulls: closed before ever being ACTIVE', () async {
      final setup = build(
        body: _envelope([
          _item(connectedAt: null, activeDurationSeconds: null),
        ]),
      );

      final entry =
          (await setup.repository.load(request)
                  as Success<RemoteSessionHistoryPage>)
              .value
              .items
              .single;

      expect(entry.connectedAt, isNull);
      expect(entry.activeDurationSeconds, isNull);
      expect(entry.neverConnected, isTrue);
      expect(entry.endedBy, RemoteSessionEndedBy.device);
    });

    test(
      'documented nulls: a live session and a device without name',
      () async {
        final setup = build(
          body: _envelope([
            _item(
              status: 'ACTIVE',
              endedAt: null,
              endedBy: null,
              activeDurationSeconds: null,
              deviceName: null,
            ),
          ]),
        );

        final entry =
            (await setup.repository.load(request)
                    as Success<RemoteSessionHistoryPage>)
                .value
                .items
                .single;

        expect(entry.status, RemoteSessionStatus.active);
        expect(entry.endedAt, isNull);
        expect(entry.endedBy, isNull);
        expect(entry.activeDurationSeconds, isNull);
        expect(entry.device.name, isNull);
        expect(entry.device.displayName, '384-729-142');
      },
    );

    test('SYSTEM is kept as it came, with no invented reason', () async {
      final setup = build(body: _envelope([_item(endedBy: 'SYSTEM')]));

      final entry =
          (await setup.repository.load(request)
                  as Success<RemoteSessionHistoryPage>)
              .value
              .items
              .single;

      expect(entry.endedBy, RemoteSessionEndedBy.system);
    });

    for (final (label, body) in [
      ('items missing', jsonEncode({'page': 1, 'limit': 20, 'total': 0})),
      (
        'totalPages missing',
        jsonEncode({'items': [], 'page': 1, 'limit': 20, 'total': 0}),
      ),
      ('technician missing', _envelope([_item(technician: null)])),
      ('duration not a number', _envelope([_item(activeDurationSeconds: 'x')])),
      ('a date that is not a date', _envelope([_item(connectedAt: 'ayer')])),
    ]) {
      test('a malformed response is not shown: $label', () async {
        final setup = build(body: body);

        final result = await setup.repository.load(request);

        expect(result, isA<Failed<RemoteSessionHistoryPage>>());
        expect((result as Failed).failure, isA<UnexpectedFailure>());
      });
    }
  });

  group('errors', () {
    Future<Failure> failureFor(int statusCode) async {
      final setup = build(statusCode: statusCode, body: '{"message":"x"}');
      final result = await setup.repository.load(request);
      return (result as Failed<RemoteSessionHistoryPage>).failure;
    }

    test('401 is an authentication failure', () async {
      expect(await failureFor(401), isA<AuthFailure>());
    });

    test('403 is an authorization failure, never a logout', () async {
      final failure = await failureFor(403);
      expect(failure, isA<ForbiddenFailure>());
      expect(failure.message, kHistoryForbiddenMessage);
    });

    test('400 is a validation failure without backend wording', () async {
      final failure = await failureFor(400);
      expect(failure, const ValidationFailure(kHistoryInvalidQueryMessage));
      expect(failure.message, isNot(contains('x')));
    });

    test('500 is a server failure', () async {
      expect(await failureFor(500), isA<ServerFailure>());
    });

    Future<Failure> transportFailure(DioExceptionType type) async {
      final dio = Dio()..httpClientAdapter = _FailingAdapter(type);
      final repository = RemoteSessionHistoryRepositoryImpl(
        remoteDataSource: RemoteSessionHistoryRemoteDataSourceImpl(
          apiClient: DioApiClient(
            config: const AppConfig(backendBaseUrl: 'http://localhost:3000'),
            dio: dio,
          ),
        ),
        tokenProvider: InMemoryUserTokenProvider('user-jwt'),
      );
      return (await repository.load(request) as Failed).failure;
    }

    for (final type in [
      DioExceptionType.connectionTimeout,
      DioExceptionType.sendTimeout,
      DioExceptionType.receiveTimeout,
    ]) {
      test('$type is a timeout, which is still a network failure', () async {
        final failure = await transportFailure(type);
        expect(failure, const TimeoutFailure());
        expect(failure, isA<NetworkFailure>());
      });
    }

    test('no connection is a network failure, not a timeout', () async {
      final failure = await transportFailure(DioExceptionType.connectionError);
      expect(failure, const NetworkFailure());
      expect(failure, isNot(isA<TimeoutFailure>()));
    });
  });
}
