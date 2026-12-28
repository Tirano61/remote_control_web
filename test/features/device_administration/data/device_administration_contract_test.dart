import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/network/api_exception.dart';
import 'package:remote_control_web/features/device_administration/data/datasources/device_administration_remote_data_source.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';

import '../../../support/device_administration_test_doubles.dart';
import '../../../support/recording_api.dart';

/// The requests and answers of "Devices administration — Web", as documented in
/// `docs/backend/ENDPOINTS.md`.
void main() {
  const id = createdDeviceId;

  const deviceBody =
      '''
{
  "id": "$id",
  "publicId": "$createdPublicId",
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
}''';

  Map<String, Object?> enrollmentBody([
    Map<String, Object?> changes = const {},
  ]) => {
    'deviceId': id,
    'publicId': createdPublicId,
    'enrollmentCode': secretCode,
    'expiresAt': '2026-03-11T09:44:02.000Z',
    ...changes,
  };

  ({DeviceAdministrationRemoteDataSource source, RecordingAdapter adapter})
  build(String body, {int statusCode = 200}) {
    final recording = buildRecordingClient(body: body, statusCode: statusCode);
    return (
      source: DeviceAdministrationRemoteDataSourceImpl(
        apiClient: recording.client,
      ),
      adapter: recording.adapter,
    );
  }

  group('POST /devices', () {
    test('sends only the given fields, with the documented names', () async {
      final (:source, :adapter) = build(deviceBody, statusCode: 201);

      final device = await source.createDevice(
        fields: const {
          DeviceField.deviceName: 'Tablet Tolva 01',
          DeviceField.manufacturer: 'Samsung',
          DeviceField.model: 'SM-X210',
          DeviceField.androidVersion: '14',
          DeviceField.appVersion: '1.0.0',
        },
        token: 'admin-jwt',
      );

      expect(adapter.captured!.method, 'POST');
      expect(adapter.captured!.uri.path, '/devices');
      expect(adapter.captured!.headers['Authorization'], 'Bearer admin-jwt');
      expect(jsonDecode(adapter.capturedBody!), {
        'name': 'Tablet Tolva 01',
        'manufacturer': 'Samsung',
        'model': 'SM-X210',
        'androidVersion': '14',
        'appVersion': '1.0.0',
      });
      // The identifier comes from the backend, never from here.
      expect(device.publicId, createdPublicId);
      expect(device.isActive, isTrue);
      expect(device.isOnline, isFalse);
    });

    test(
      'an empty form is an empty object, which the contract accepts',
      () async {
        final (:source, :adapter) = build(deviceBody, statusCode: 201);

        await source.createDevice(fields: const {}, token: 't');

        expect(jsonDecode(adapter.capturedBody!), isEmpty);
      },
    );
  });

  group('PATCH /devices/:id', () {
    test('an edit carries the changed fields and nothing else', () async {
      final (:source, :adapter) = build(deviceBody);

      await source.updateDevice(
        id: id,
        changes: const {DeviceField.deviceName: 'Tablet Tolva 02'},
        token: 't',
      );

      expect(adapter.captured!.method, 'PATCH');
      expect(adapter.captured!.uri.path, '/devices/$id');
      expect(jsonDecode(adapter.capturedBody!), {'name': 'Tablet Tolva 02'});
    });

    test('an alias travels as such, and removing it is a null', () async {
      for (final (alias, sent) in [('Galpón', 'Galpón'), ('', null)]) {
        final (:source, :adapter) = build(deviceBody);

        await source.updateDevice(
          id: id,
          changes: {DeviceField.alias: alias},
          token: 't',
        );

        expect(jsonDecode(adapter.capturedBody!), {'alias': sent});
      }
    });

    for (final isActive in [true, false]) {
      test('isActive: $isActive travels alone', () async {
        final (:source, :adapter) = build(deviceBody);

        await source.setDeviceActive(id: id, isActive: isActive, token: 't');

        expect(adapter.captured!.method, 'PATCH');
        expect(adapter.captured!.uri.path, '/devices/$id');
        expect(jsonDecode(adapter.capturedBody!), {'isActive': isActive});
      });
    }
  });

  group('POST /devices/:id/enrollment', () {
    test('has no body and reads the code and its expiry', () async {
      final (:source, :adapter) = build(
        jsonEncode(enrollmentBody()),
        statusCode: 201,
      );

      final code = await source.createEnrollment(deviceId: id, token: 't');

      expect(adapter.captured!.method, 'POST');
      expect(adapter.captured!.uri.path, '/devices/$id/enrollment');
      expect(adapter.capturedBody ?? '', isEmpty);
      expect(code.value, secretCode);
      expect(code.publicId, createdPublicId);
      expect(code.expiresAt, DateTime.utc(2026, 3, 11, 9, 44, 2));
    });

    test('keeps the zeros at the start of a code', () async {
      final (:source, adapter: _) = build(
        jsonEncode(enrollmentBody({'enrollmentCode': '000042'})),
      );

      final code = await source.createEnrollment(deviceId: id, token: 't');

      expect(code.value, '000042');
    });

    final malformed = <String, Map<String, Object?>>{
      'of another device': {'deviceId': 'another'},
      'without a public id': {'publicId': null},
      'whose code is a number': {'enrollmentCode': 482719},
      'whose code has five digits': {'enrollmentCode': '48271'},
      'without an expiry': {'expiresAt': null},
      'with an unreadable expiry': {'expiresAt': 'pronto'},
    };
    for (final MapEntry(key: name, value: changes) in malformed.entries) {
      test('an answer $name is refused, without quoting it', () async {
        final (:source, adapter: _) = build(
          jsonEncode(enrollmentBody(changes)),
        );

        await expectLater(
          source.createEnrollment(deviceId: id, token: 't'),
          throwsA(
            isA<MalformedResponseApiException>().having(
              (error) => error.toString(),
              'toString',
              isNot(contains('4827')),
            ),
          ),
        );
      });
    }
  });
}
