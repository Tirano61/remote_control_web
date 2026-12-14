import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/config/app_config.dart';
import 'package:remote_control_web/core/network/api_exception.dart';
import 'package:remote_control_web/core/network/dio_api_client.dart';
import 'package:remote_control_web/features/devices/data/datasources/devices_remote_data_source.dart';
import 'package:remote_control_web/features/devices/domain/entities/device.dart';
import 'package:remote_control_web/features/devices/domain/entities/device_diagnostics.dart';

import '../../../support/recording_api.dart';

/// Response bodies copied verbatim from
/// `docs/backend/ENDPOINTS.md` → "Devices administration — Web".
const String devicesResponseBody = '''
[
  {
    "id": "550e8400-e29b-41d4-a716-446655440000",
    "publicId": "384-729-142",
    "name": "Tablet Tolva 01",
    "manufacturer": "Samsung",
    "model": "SM-X210",
    "androidVersion": "14",
    "appVersion": "1.0.0",
    "isActive": true,
    "isOnline": true,
    "lastConnectedAt": "2026-03-12T07:58:41.512Z",
    "lastDisconnectedAt": "2026-03-11T18:02:13.087Z",
    "diagnostics": {
      "appVersion": "1.4.0",
      "appBuildNumber": "42",
      "batteryLevel": 78,
      "isCharging": true,
      "reportedAt": "2026-03-12T07:58:44.903Z"
    },
    "createdAt": "2026-03-11T09:14:02.000Z",
    "updatedAt": "2026-03-11T09:20:31.000Z"
  }
]
''';

/// `POST /devices` → Response 201 of the same document: both presence
/// timestamps `null`, the device has never connected; `diagnostics` `null`,
/// it has never published any.
const String createdDeviceResponseBody = '''
{
  "id": "550e8400-e29b-41d4-a716-446655440000",
  "publicId": "384-729-142",
  "name": "Tablet Tolva 01",
  "manufacturer": "Samsung",
  "model": "SM-X210",
  "androidVersion": "14",
  "appVersion": "1.0.0",
  "isActive": true,
  "isOnline": false,
  "lastConnectedAt": null,
  "lastDisconnectedAt": null,
  "diagnostics": null,
  "createdAt": "2026-03-11T09:14:02.000Z",
  "updatedAt": "2026-03-11T09:14:02.000Z"
}
''';

/// A device object as a backend older than BACKEND Prompt 40 sent it: no
/// presence timestamps and no `diagnostics` at all.
const String deviceResponseBody = '''
{
  "id": "550e8400-e29b-41d4-a716-446655440000",
  "publicId": "384-729-142",
  "name": "Tablet Tolva 01",
  "manufacturer": "Samsung",
  "model": "SM-X210",
  "androidVersion": "14",
  "appVersion": "1.0.0",
  "isActive": true,
  "isOnline": false,
  "createdAt": "2026-03-11T09:14:02.000Z",
  "updatedAt": "2026-03-11T09:20:31.000Z"
}
''';

({DevicesRemoteDataSource dataSource, RecordingAdapter adapter})
buildDataSource({
  String baseUrl = 'http://localhost:3000',
  int statusCode = 200,
  String body = '[]',
}) {
  final (:client, :adapter) = buildRecordingClient(
    baseUrl: baseUrl,
    statusCode: statusCode,
    body: body,
  );
  return (
    dataSource: DevicesRemoteDataSourceImpl(apiClient: client),
    adapter: adapter,
  );
}

void main() {
  group('GET /devices', () {
    test('uses GET on /devices with a Bearer User JWT and no query', () async {
      final (:dataSource, :adapter) = buildDataSource(body: devicesResponseBody);

      await dataSource.fetchDevices(token: 'user-jwt');

      final request = adapter.captured!;
      expect(request.method, 'GET');
      expect(request.uri.path, '/devices');
      expect(request.uri.toString(), 'http://localhost:3000/devices');
      // The contract documents no body and no query parameters.
      expect(request.uri.queryParameters, isEmpty);
      expect(request.data, isNull);
      expect(request.headers['Authorization'], 'Bearer user-jwt');
    });

    test('accepts the documented 200 array response shape', () async {
      final (:dataSource, adapter: _) = buildDataSource(
        body: devicesResponseBody,
      );

      final devices = await dataSource.fetchDevices(token: 'user-jwt');

      expect(devices, hasLength(1));
      final device = devices.single;
      expect(device.id, '550e8400-e29b-41d4-a716-446655440000');
      expect(device.publicId, '384-729-142');
      expect(device.name, 'Tablet Tolva 01');
      expect(device.manufacturer, 'Samsung');
      expect(device.model, 'SM-X210');
      expect(device.androidVersion, '14');
      expect(device.appVersion, '1.0.0');
      expect(device.isActive, isTrue);
      expect(device.isOnline, isTrue);
      expect(device.createdAt, DateTime.parse('2026-03-11T09:14:02.000Z'));
      expect(device.updatedAt, DateTime.parse('2026-03-11T09:20:31.000Z'));
      expect(
        device.lastConnectedAt,
        DateTime.parse('2026-03-12T07:58:41.512Z'),
      );
      expect(
        device.lastDisconnectedAt,
        DateTime.parse('2026-03-11T18:02:13.087Z'),
      );
    });

    group('presence timestamps (BACKEND Prompt 40)', () {
      test('1. both dates: the UTC instants sent, to the ms', () async {
        final (:dataSource, adapter: _) = buildDataSource(
          body: devicesResponseBody,
        );

        final device = (await dataSource.fetchDevices(token: 'jwt')).single;

        expect(device.lastConnectedAt!.isUtc, isTrue);
        expect(device.lastDisconnectedAt!.isUtc, isTrue);
        expect(
          device.lastConnectedAt,
          DateTime.utc(2026, 3, 12, 7, 58, 41, 512),
        );
        expect(
          device.lastDisconnectedAt,
          DateTime.utc(2026, 3, 11, 18, 2, 13, 87),
        );
        // Presence stays the backend's `isOnline`, whatever the dates say:
        // here the last disconnection is older than the last connection and
        // the device is ONLINE; nothing is derived from that.
        expect(device.isOnline, isTrue);
        // updatedAt is not touched by them.
        expect(device.updatedAt, DateTime.utc(2026, 3, 11, 9, 20, 31));
      });

      test('2. explicit nulls: a device that never connected', () async {
        final (:dataSource, adapter: _) = buildDataSource(
          body: '[$createdDeviceResponseBody]',
        );

        final device = (await dataSource.fetchDevices(token: 'jwt')).single;

        expect(device.lastConnectedAt, isNull);
        expect(device.lastDisconnectedAt, isNull);
        expect(device.isOnline, isFalse);
      });

      test('3. absent fields: a backend older than the contract', () async {
        final (:dataSource, adapter: _) = buildDataSource(
          body: '[$deviceResponseBody]',
        );

        final device = (await dataSource.fetchDevices(token: 'jwt')).single;

        // The row is still read; the dates are simply unknown.
        expect(device.publicId, '384-729-142');
        expect(device.lastConnectedAt, isNull);
        expect(device.lastDisconnectedAt, isNull);
        expect(device.updatedAt, DateTime.utc(2026, 3, 11, 9, 20, 31));
      });

      test('only one of them present', () async {
        final (:dataSource, adapter: _) = buildDataSource(
          body: '[{"id":"a","publicId":"111-222-333","isActive":true,'
              '"isOnline":false,"lastConnectedAt":"2026-12-10T12:35:00.000Z",'
              '"lastDisconnectedAt":null}]',
        );

        final device = (await dataSource.fetchDevices(token: 'jwt')).single;

        expect(device.lastConnectedAt, DateTime.utc(2026, 12, 10, 12, 35));
        // Not deduced from the other one: unknown stays unknown.
        expect(device.lastDisconnectedAt, isNull);
      });

      test('an unreadable value is unknown, not a failed list', () async {
        final (:dataSource, adapter: _) = buildDataSource(
          body: '[{"id":"a","publicId":"111-222-333","isActive":true,'
              '"isOnline":true,"lastConnectedAt":"ayer",'
              '"lastDisconnectedAt":1765370100000}]',
        );

        final device = (await dataSource.fetchDevices(token: 'jwt')).single;

        expect(device.isOnline, isTrue);
        expect(device.lastConnectedAt, isNull);
        expect(device.lastDisconnectedAt, isNull);
      });

      test('a change of either date is a different device value', () async {
        // Equality drives every rebuild of the board and of the detail: a
        // refresh that only moves a date must not be swallowed as "same".
        final (:dataSource, adapter: _) = buildDataSource(
          body: devicesResponseBody,
        );
        final before = (await dataSource.fetchDevices(token: 'jwt')).single;
        final (dataSource: next, adapter: _) = buildDataSource(
          body: devicesResponseBody.replaceFirst(
            '2026-03-12T07:58:41.512Z',
            '2026-03-12T08:10:00.000Z',
          ),
        );
        final after = (await next.fetchDevices(token: 'jwt')).single;

        expect(after, isNot(before));
        expect(after.isOnline, before.isOnline);
      });
    });

    group('diagnostics (BACKEND Prompt 41)', () {
      /// One device whose `diagnostics` property is [diagnostics], verbatim.
      String withDiagnostics(String diagnostics) =>
          '[{"id":"a","publicId":"111-222-333","isActive":true,'
          '"isOnline":true,"appVersion":"1.0.0","diagnostics":$diagnostics}]';

      Future<Device> readSingle(String body) async {
        final (:dataSource, adapter: _) = buildDataSource(body: body);
        return (await dataSource.fetchDevices(token: 'jwt')).single;
      }

      const reportedAt = '"reportedAt":"2026-12-14T12:00:00.000Z"';

      test('1/12/13/15. the documented object, every field as sent', () async {
        final device = (await buildDataSource(
          body: devicesResponseBody,
        ).dataSource.fetchDevices(token: 'jwt')).single;

        expect(
          device.diagnostics,
          DeviceDiagnostics(
            appVersion: '1.4.0',
            appBuildNumber: '42',
            batteryLevel: 78,
            isCharging: true,
            reportedAt: DateTime.utc(2026, 3, 12, 7, 58, 44, 903),
          ),
        );
        expect(device.diagnostics!.reportedAt!.isUtc, isTrue);
        // 14. The declared version is a different field, left untouched.
        expect(device.appVersion, '1.0.0');
        // Not presence, not a record change.
        expect(device.isOnline, isTrue);
        expect(device.updatedAt, DateTime.utc(2026, 3, 11, 9, 20, 31));
      });

      test('2. null: the tablet never published', () async {
        final device = await readSingle('[$createdDeviceResponseBody]');

        expect(device.diagnostics, isNull);
        expect(device.publicId, '384-729-142');
      });

      test('3/42. absent: a backend older than the contract', () async {
        final device = await readSingle('[$deviceResponseBody]');

        expect(device.diagnostics, isNull);
        expect(device.publicId, '384-729-142');
        expect(device.isOnline, isFalse);
        expect(device.appVersion, '1.0.0');
      });

      test('4/44. partial: only the readings received', () async {
        final device = await readSingle(
          withDiagnostics(
            '{"appVersion":null,"appBuildNumber":null,"batteryLevel":40,'
            '"isCharging":null,$reportedAt}',
          ),
        );

        expect(
          device.diagnostics,
          DeviceDiagnostics(
            batteryLevel: 40,
            reportedAt: DateTime.utc(2026, 12, 14, 12),
          ),
        );
        expect(device.diagnostics!.hasReadings, isTrue);
      });

      test('5-6. 0 and 100 are levels, not missing values', () async {
        final empty = await readSingle(
          withDiagnostics('{"batteryLevel":0,$reportedAt}'),
        );
        final full = await readSingle(
          withDiagnostics('{"batteryLevel":100,$reportedAt}'),
        );

        expect(empty.diagnostics!.batteryLevel, 0);
        expect(full.diagnostics!.batteryLevel, 100);
      });

      test('7. a level not sent is null, never 0', () async {
        final device = await readSingle(
          withDiagnostics('{"isCharging":false,$reportedAt}'),
        );

        expect(device.diagnostics!.batteryLevel, isNull);
        expect(device.diagnostics!.isCharging, isFalse);
      });

      test('8. an invalid level is null, the other fields survive', () async {
        for (final level in [
          '"78"',
          '78.5',
          '-1',
          '101',
          'true',
          '[78]',
          '{"value":78}',
        ]) {
          final device = await readSingle(
            withDiagnostics(
              '{"batteryLevel":$level,"isCharging":true,'
              '"appVersion":"1.4.8",$reportedAt}',
            ),
          );

          expect(device.diagnostics!.batteryLevel, isNull, reason: level);
          expect(device.diagnostics!.isCharging, isTrue, reason: level);
          expect(device.diagnostics!.appVersion, '1.4.8', reason: level);
          expect(
            device.diagnostics!.reportedAt,
            DateTime.utc(2026, 12, 14, 12),
            reason: level,
          );
        }
      });

      test('a level with no fractional part reads the same on every '
          'platform', () async {
        final device = await readSingle(
          withDiagnostics('{"batteryLevel":78.0,$reportedAt}'),
        );

        expect(device.diagnostics!.batteryLevel, 78);
      });

      test('9-11. isCharging true, false and null as sent', () async {
        for (final (json, expected) in [
          ('true', true),
          ('false', false),
          ('null', null),
        ]) {
          final device = await readSingle(
            withDiagnostics(
              '{"isCharging":$json,"batteryLevel":50,$reportedAt}',
            ),
          );
          expect(device.diagnostics!.isCharging, expected, reason: json);
        }
      });

      test('an isCharging that is not a JSON boolean is unknown, '
          'not false', () async {
        for (final value in ['"true"', '"false"', '1', '0', '"CHARGING"']) {
          final device = await readSingle(
            withDiagnostics(
              '{"isCharging":$value,"batteryLevel":50,$reportedAt}',
            ),
          );
          expect(device.diagnostics!.isCharging, isNull, reason: value);
          expect(device.diagnostics!.batteryLevel, 50, reason: value);
        }
      });

      test('12-13. versions that are not SemVer are kept as text', () async {
        final device = await readSingle(
          withDiagnostics(
            '{"appVersion":"2026.12 beta","appBuildNumber":"1.4.0-beta.2+7",'
            '$reportedAt}',
          ),
        );

        expect(device.diagnostics!.appVersion, '2026.12 beta');
        expect(device.diagnostics!.appBuildNumber, '1.4.0-beta.2+7');
      });

      test('a malformed version or build is never shown', () async {
        final longVersion = 'v' * 65;
        for (final (version, build) in [
          ('""', '""'),
          ('"   "', '"4 2"'),
          ('"1.4.8\\u202E"', '42'),
          ('"1.4\\u200B.8"', '"48\\n"'),
          ('"1.4.8\\nfalso"', '"${'4' * 33}"'),
          ('"$longVersion"', '"48;drop"'),
          ('148', 'true'),
        ]) {
          final device = await readSingle(
            withDiagnostics(
              '{"appVersion":$version,"appBuildNumber":$build,'
              '"batteryLevel":64,$reportedAt}',
            ),
          );
          expect(device.diagnostics!.appVersion, isNull, reason: version);
          expect(device.diagnostics!.appBuildNumber, isNull, reason: build);
          expect(device.diagnostics!.batteryLevel, 64, reason: version);
        }
      });

      test('16. no readable reportedAt: the readings are kept', () async {
        for (final value in [
          '"reportedAt":null',
          '"reportedAt":"ayer"',
          '"reportedAt":1765713600000',
          '"other":1',
        ]) {
          final device = await readSingle(
            withDiagnostics('{"batteryLevel":30,"isCharging":false,$value}'),
          );
          expect(device.diagnostics, isNotNull, reason: value);
          expect(device.diagnostics!.reportedAt, isNull, reason: value);
          expect(device.diagnostics!.batteryLevel, 30, reason: value);
          expect(device.diagnostics!.isCharging, isFalse, reason: value);
        }
      });

      test('a diagnostics value that is not an object is no diagnostics, '
          'and the list is still read', () async {
        for (final value in [
          '"78 %"',
          '78',
          'true',
          '[]',
          '[{"batteryLevel":5}]',
        ]) {
          final (:dataSource, adapter: _) = buildDataSource(
            body:
                '[{"id":"a","publicId":"111-222-333","isActive":true,'
                '"isOnline":true,"diagnostics":$value},'
                '{"id":"b","publicId":"444-555-666","isActive":true,'
                '"isOnline":false,"diagnostics":{"batteryLevel":12,'
                '$reportedAt}}]',
          );

          final devices = await dataSource.fetchDevices(token: 'jwt');

          expect(devices, hasLength(2), reason: value);
          expect(devices.first.diagnostics, isNull, reason: value);
          expect(devices.last.diagnostics!.batteryLevel, 12, reason: value);
        }
      });

      test('an empty object is kept: the backend has a record, nothing is '
          'readable in it', () async {
        final device = await readSingle(withDiagnostics('{}'));

        expect(device.diagnostics, const DeviceDiagnostics());
        expect(device.diagnostics!.hasReadings, isFalse);
      });

      test('26. a diagnostics change alone is a new device value', () async {
        // Equality drives every rebuild of the board and of the detail: a
        // refresh where only the battery moved must not be swallowed.
        final before = (await buildDataSource(
          body: devicesResponseBody,
        ).dataSource.fetchDevices(token: 'jwt')).single;
        final after = (await buildDataSource(
          body: devicesResponseBody.replaceFirst(
            '"batteryLevel": 78',
            '"batteryLevel": 77',
          ),
        ).dataSource.fetchDevices(token: 'jwt')).single;
        final dated = (await buildDataSource(
          body: devicesResponseBody.replaceFirst(
            '2026-03-12T07:58:44.903Z',
            '2026-03-12T08:30:00.000Z',
          ),
        ).dataSource.fetchDevices(token: 'jwt')).single;

        expect(after, isNot(before));
        expect(after.diagnostics!.batteryLevel, 77);
        expect(dated, isNot(before));
        expect(after.isOnline, before.isOnline);
        expect(after.lastConnectedAt, before.lastConnectedAt);
      });
    });

    test('accepts a device created with an empty body (null fields)', () async {
      final (:dataSource, adapter: _) = buildDataSource(
        body: '[{"id":"a","publicId":"111-222-333","name":null,'
            '"manufacturer":null,"model":null,"androidVersion":null,'
            '"appVersion":null,"isActive":true,"isOnline":false,'
            '"createdAt":"2026-03-11T09:14:02.000Z",'
            '"updatedAt":"2026-03-11T09:14:02.000Z"}]',
      );

      final device = (await dataSource.fetchDevices(token: 'jwt')).single;

      expect(device.name, isNull);
      expect(device.model, isNull);
      expect(device.androidVersion, isNull);
      // The readable id is used when there is no name.
      expect(device.displayName, '111-222-333');
    });

    test('an empty list is a valid response', () async {
      final (:dataSource, adapter: _) = buildDataSource(body: '[]');

      expect(await dataSource.fetchDevices(token: 'jwt'), isEmpty);
    });

    test('surfaces 401 when the User JWT is missing or expired', () async {
      final (:dataSource, adapter: _) = buildDataSource(
        statusCode: 401,
        body: '{"message":"Unauthorized"}',
      );

      expect(
        () => dataSource.fetchDevices(token: 'expired'),
        throwsA(
          isA<HttpApiException>().having((e) => e.statusCode, 'status', 401),
        ),
      );
    });

    test('surfaces 403 for a user without role admin/tecnico', () async {
      final (:dataSource, adapter: _) = buildDataSource(
        statusCode: 403,
        body: '{"message":"Forbidden resource"}',
      );

      expect(
        () => dataSource.fetchDevices(token: 'jwt'),
        throwsA(
          isA<HttpApiException>().having((e) => e.statusCode, 'status', 403),
        ),
      );
    });

    test('rejects a 200 body that is not an array', () async {
      final (:dataSource, adapter: _) = buildDataSource(body: '{"id":"a"}');

      expect(
        () => dataSource.fetchDevices(token: 'jwt'),
        throwsA(isA<MalformedResponseApiException>()),
      );
    });

    test('rejects a row without isOnline', () async {
      final (:dataSource, adapter: _) = buildDataSource(
        body: '[{"id":"a","publicId":"111-222-333","isActive":true}]',
      );

      expect(
        () => dataSource.fetchDevices(token: 'jwt'),
        throwsA(isA<MalformedResponseApiException>()),
      );
    });
  });

  group('GET /devices/:id', () {
    test('uses GET on /devices/<uuid> with a Bearer User JWT', () async {
      final (:dataSource, :adapter) = buildDataSource(body: deviceResponseBody);

      await dataSource.fetchDevice(
        id: '550e8400-e29b-41d4-a716-446655440000',
        token: 'user-jwt',
      );

      final request = adapter.captured!;
      expect(request.method, 'GET');
      expect(
        request.uri.path,
        '/devices/550e8400-e29b-41d4-a716-446655440000',
      );
      expect(request.headers['Authorization'], 'Bearer user-jwt');
      expect(request.data, isNull);
    });

    test('accepts the same object shape as one list element', () async {
      final (:dataSource, adapter: _) = buildDataSource(body: deviceResponseBody);

      final device = await dataSource.fetchDevice(id: 'x', token: 'jwt');

      expect(device.publicId, '384-729-142');
      // isOnline is presence, isActive is the persisted administrative state.
      expect(device.isOnline, isFalse);
      expect(device.isActive, isTrue);
    });

    test('carries the presence timestamps like a list element', () async {
      final (:dataSource, adapter: _) = buildDataSource(
        body: devicesResponseBody.trim().substring(
          1,
          devicesResponseBody.trim().length - 1,
        ),
      );

      final device = await dataSource.fetchDevice(id: 'x', token: 'jwt');

      expect(device.lastConnectedAt, DateTime.utc(2026, 3, 12, 7, 58, 41, 512));
      expect(
        device.lastDisconnectedAt,
        DateTime.utc(2026, 3, 11, 18, 2, 13, 87),
      );
    });

    test('carries diagnostics like a list element', () async {
      final (:dataSource, adapter: _) = buildDataSource(
        body: devicesResponseBody.trim().substring(
          1,
          devicesResponseBody.trim().length - 1,
        ),
      );

      final device = await dataSource.fetchDevice(id: 'x', token: 'jwt');

      expect(device.diagnostics!.appVersion, '1.4.0');
      expect(device.diagnostics!.batteryLevel, 78);
      expect(
        device.diagnostics!.reportedAt,
        DateTime.utc(2026, 3, 12, 7, 58, 44, 903),
      );
    });

    test('surfaces 404 for an unknown device', () async {
      final (:dataSource, adapter: _) = buildDataSource(
        statusCode: 404,
        body: '{"message":"Device not found"}',
      );

      expect(
        () => dataSource.fetchDevice(id: 'x', token: 'jwt'),
        throwsA(
          isA<HttpApiException>().having((e) => e.statusCode, 'status', 404),
        ),
      );
    });
  });

  group('base URL', () {
    test('device routes are mounted at the root, with no global prefix', () async {
      final (:dataSource, :adapter) = buildDataSource(
        baseUrl: 'https://w4qb7jsw-3000.brs.devtunnels.ms/',
        body: devicesResponseBody,
      );

      await dataSource.fetchDevices(token: 'jwt');

      expect(
        adapter.captured!.uri.toString(),
        'https://w4qb7jsw-3000.brs.devtunnels.ms/devices',
      );
    });
  });

  group('security', () {
    test('the token never leaks into the transport exception', () async {
      final (:dataSource, adapter: _) = buildDataSource(
        statusCode: 401,
        body: '{"message":"Unauthorized"}',
      );

      try {
        await dataSource.fetchDevices(token: 'super-secret-jwt');
        fail('expected an HttpApiException');
      } on HttpApiException catch (exception) {
        expect(exception.toString(), isNot(contains('super-secret-jwt')));
        expect(exception.toString(), contains('401'));
      }
    });

    test('the shared client installs no interceptor of its own', () {
      // Request headers carry the User JWT and login bodies carry passwords,
      // so DioApiClient must never attach a logging interceptor.
      final dio = Dio();
      final before = dio.interceptors.length;

      DioApiClient(
        config: const AppConfig(backendBaseUrl: 'http://localhost:3000'),
        dio: dio,
      );

      expect(dio.interceptors.length, before);
      expect(dio.interceptors.whereType<LogInterceptor>(), isEmpty);
    });
  });
}
