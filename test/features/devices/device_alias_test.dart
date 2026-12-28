import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/devices/data/models/device_dto.dart';
import 'package:remote_control_web/features/devices/domain/search/device_text_match.dart';
import 'package:remote_control_web/features/remote_session/data/models/remote_session_dto.dart';
import 'package:remote_control_web/features/remote_session_history/data/models/remote_session_history_dto.dart';
import 'package:remote_control_web/features/support/data/models/support_request_dto.dart';

import '../../support/console_test_doubles.dart';

const Object _absent = Object();

/// The `device` of each answer that carries one, as `ENDPOINTS.md` documents
/// it. The alias of all of them is the current one.
Map<String, dynamic> _device(Object? alias) => {
  'id': deviceId,
  'publicId': '384-729-142',
  'name': 'Tablet Tolva 01',
  if (alias != _absent) 'alias': alias,
  'isActive': true,
  'isOnline': true,
  'createdAt': '2026-03-11T09:14:02.000Z',
  'updatedAt': '2026-03-11T09:20:31.000Z',
};

final Map<String, String? Function(Object? alias)> _reads = {
  'GET /devices': (alias) => DeviceDto.fromJson(_device(alias)).alias,
  'GET /support-requests': (alias) => SupportRequestDto.fromJson({
    'id': requestId,
    'deviceId': deviceId,
    'status': 'WAITING',
    'createdAt': '2026-03-11T09:30:00.000Z',
    'device': _device(alias),
  }).device!.alias,
  'GET /remote-sessions/current': (alias) => RemoteSessionDto.fromJson({
    'id': 'session-id',
    'supportRequestId': requestId,
    'status': 'ACTIVE',
    'createdAt': '2026-03-11T09:33:41.000Z',
    'device': _device(alias),
  }).device!.alias,
  'GET /remote-sessions/history': (alias) =>
      RemoteSessionHistoryDto.pageFromJson({
        'items': [
          {
            'id': 'session-id',
            'supportRequestId': requestId,
            'status': 'CLOSED',
            'createdAt': '2026-03-11T09:33:41.000Z',
            'connectedAt': '2026-03-11T09:33:58.000Z',
            'endedAt': '2026-03-11T09:51:12.000Z',
            'endedBy': 'DEVICE',
            'activeDurationSeconds': 1034,
            'device': _device(alias),
            'technician': {'id': technicianId, 'name': 'Ana'},
          },
        ],
        'page': 1,
        'limit': 20,
        'total': 1,
        'totalPages': 1,
      }).items.single.device.alias,
};

void main() {
  for (final MapEntry(key: route, value: aliasOf) in _reads.entries) {
    test('$route: the alias, or none', () {
      expect(aliasOf('Balanza del galpón'), 'Balanza del galpón');
      expect(aliasOf(null), isNull);
      // A backend from before the alias.
      expect(aliasOf(_absent), isNull);
    });
  }

  group('search', () {
    final device = buildDevice(name: 'Tolva 01', alias: 'Balanza del Galpón');

    test('finds a device by its alias, ignoring case and accents', () {
      expect(deviceMatchesText(device, 'galpon'), isTrue);
      expect(deviceMatchesText(device, ' BALANZA DEL '), isTrue);
    });

    test('its name and identifier still find it', () {
      expect(deviceMatchesText(device, 'tolva'), isTrue);
      expect(deviceMatchesText(device, '132491'), isTrue);
    });

    test('a device without alias does not match "null"', () {
      expect(deviceMatchesText(buildDevice(), 'null'), isFalse);
      expect(deviceMatchesText(buildDevice(), 'galpon'), isFalse);
    });
  });
}
