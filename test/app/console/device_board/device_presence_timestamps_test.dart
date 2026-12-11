import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/console/device_board/device_board_entry.dart';
import 'package:remote_control_web/app/console/device_board/device_presence_timestamps.dart';
import 'package:remote_control_web/features/devices/domain/entities/device.dart';
import 'package:remote_control_web/features/remote_session_history/domain/time/local_calendar.dart';
import 'package:remote_control_web/features/remote_session_history/presentation/format/history_labels.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/history_test_doubles.dart';

/// WEB Prompt 32: the shared wording and format of `lastConnectedAt` /
/// `lastDisconnectedAt`.
void main() {
  const argentina = FixedOffsetLocalCalendar(Duration(hours: -3));

  Device device({
    bool isOnline = false,
    DateTime? connected,
    DateTime? disconnected,
  }) => buildDevice(
    isOnline: isOnline,
    lastConnectedAt: connected,
    lastDisconnectedAt: disconnected,
  );

  group('format', () {
    test('5. a valid instant: dd/MM/yyyy HH:mm on the local clock', () {
      expect(
        presenceTimestampLabel(argentina, DateTime.utc(2026, 12, 10, 12, 35)),
        '10/12/2026 09:35',
      );
    });

    test('4. UTC to local: the day changes when the clock does', () {
      // 01:05 UTC on the 11th is still the evening of the 10th in UTC−3.
      expect(
        presenceTimestampLabel(argentina, DateTime.utc(2026, 12, 11, 1, 5)),
        '10/12/2026 22:05',
      );
      const india = FixedOffsetLocalCalendar(Duration(hours: 5, minutes: 30));
      expect(
        presenceTimestampLabel(india, DateTime.utc(2026, 12, 10, 20, 0)),
        '11/12/2026 01:30',
      );
    });

    test('4. the offset in force at that instant, across a DST change', () {
      final calendar = SwitchingOffsetLocalCalendar(
        changeAt: DateTime.utc(2026, 10, 4, 3),
        before: const Duration(hours: -4),
        after: const Duration(hours: -3),
      );
      expect(
        presenceTimestampLabel(calendar, DateTime.utc(2026, 10, 4, 2, 30)),
        '03/10/2026 22:30',
      );
      expect(
        presenceTimestampLabel(calendar, DateTime.utc(2026, 10, 4, 3, 30)),
        '04/10/2026 00:30',
      );
    });

    test('4. the browser zone: the fields of DateTime.toLocal()', () {
      final instant = DateTime.utc(2026, 12, 10, 12, 35, 41, 512);
      final local = instant.toLocal();
      String two(int n) => n.toString().padLeft(2, '0');

      expect(
        presenceTimestampLabel(const SystemLocalCalendar(), instant),
        '${two(local.day)}/${two(local.month)}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}',
      );
    });

    test('a missing instant reads No disponible', () {
      expect(presenceTimestampLabel(argentina, null), 'No disponible');
    });

    test('6. the very format of every other date of the detail', () {
      final instant = DateTime.utc(2026, 3, 11, 9, 14, 2);
      expect(
        presenceTimestampLabel(argentina, instant),
        historyDateTimeLabel(argentina, instant),
      );
    });

    test('never the raw ISO string', () {
      final label = presenceTimestampLabel(
        argentina,
        DateTime.parse('2026-03-12T07:58:41.512Z'),
      );
      expect(label, '12/03/2026 04:58');
      expect(label, isNot(contains('T')));
      expect(label, isNot(contains('Z')));
    });
  });

  group('record: isOnline decides, the dates only qualify', () {
    final t1 = DateTime.utc(2026, 12, 10, 12, 0);
    final t2 = DateTime.utc(2026, 12, 10, 12, 30);

    test('9. never connected', () {
      expect(DevicePresenceRecord.of(device()), DevicePresenceRecord.none);
    });

    test('7. online, whatever the dates', () {
      for (final candidate in [
        device(isOnline: true),
        device(isOnline: true, connected: t2, disconnected: t1),
        // Even a disconnection newer than the connection: presence is
        // isOnline, never a comparison of timestamps.
        device(isOnline: true, connected: t1, disconnected: t2),
      ]) {
        expect(
          DevicePresenceRecord.of(candidate),
          DevicePresenceRecord.online,
        );
      }
    });

    test('8. offline with its end recorded', () {
      expect(
        DevicePresenceRecord.of(device(connected: t1, disconnected: t2)),
        DevicePresenceRecord.offlineEndRecorded,
      );
      // Same instant: still the end of that presence.
      expect(
        DevicePresenceRecord.of(device(connected: t1, disconnected: t1)),
        DevicePresenceRecord.offlineEndRecorded,
      );
      // Only the disconnection is known.
      expect(
        DevicePresenceRecord.of(device(disconnected: t1)),
        DevicePresenceRecord.offlineEndRecorded,
      );
    });

    test('offline after a crash: the end was not recorded', () {
      expect(
        DevicePresenceRecord.of(device(connected: t1)),
        DevicePresenceRecord.offlineEndNotRecorded,
      );
      expect(
        DevicePresenceRecord.of(device(connected: t2, disconnected: t1)),
        DevicePresenceRecord.offlineEndNotRecorded,
      );
    });

    test('27. an answer without the fields: presence kept, dates unknown', () {
      // A backend older than the contract sends neither field.
      final online = device(isOnline: true);
      expect(DevicePresenceRecord.of(online), DevicePresenceRecord.online);
      expect(
        devicePresenceSummary(argentina, online),
        'Última conexión: No disponible',
      );
      final offline = device();
      expect(DevicePresenceRecord.of(offline), DevicePresenceRecord.none);
      expect(
        devicePresenceSummary(argentina, offline),
        'Última conexión: No disponible',
      );
    });
  });

  group('row summary and detail notes', () {
    final connected = DateTime.utc(2026, 12, 10, 12, 35);
    final disconnected = DateTime.utc(2026, 12, 10, 13, 2);
    final older = DateTime.utc(2026, 12, 9, 18, 2);

    test('7. online: the last connection', () {
      final value = device(
        isOnline: true,
        connected: connected,
        disconnected: older,
      );
      expect(
        devicePresenceSummary(argentina, value),
        'Última conexión: 10/12/2026 09:35',
      );
      const record = DevicePresenceRecord.online;
      expect(
        lastConnectedNote(record, value),
        contains('posterior al inicio de la conexión actual'),
      );
      // A previous disconnection is shown as such, never as the current one.
      expect(
        lastDisconnectedNote(record, value),
        'Desconexión anterior: el dispositivo está conectado ahora.',
      );
    });

    test('8. offline: the detected disconnection', () {
      final value = device(connected: connected, disconnected: disconnected);
      expect(
        devicePresenceSummary(argentina, value),
        'Última desconexión detectada: 10/12/2026 10:02',
      );
      expect(
        lastDisconnectedNote(DevicePresenceRecord.of(value), value),
        contains('detectó la desconexión'),
      );
    });

    test('9. never connected: No disponible, nothing deduced', () {
      final value = device();
      expect(
        devicePresenceSummary(argentina, value),
        'Última conexión: No disponible',
      );
      expect(
        devicePresenceDetails(argentina, value),
        'Última conexión: No disponible\n'
        'Última desconexión detectada: No disponible',
      );
      final record = DevicePresenceRecord.of(value);
      expect(lastConnectedNote(record, value), contains('ninguna conexión'));
      expect(
        lastDisconnectedNote(record, value),
        contains('ninguna desconexión'),
      );
    });

    test('a crash: an older disconnection is not the latest one', () {
      final value = device(connected: connected, disconnected: older);
      expect(
        devicePresenceSummary(argentina, value),
        'Última conexión: 10/12/2026 09:35 · desconexión no registrada',
      );
      expect(
        lastDisconnectedNote(DevicePresenceRecord.of(value), value),
        startsWith('Anterior a la última conexión'),
      );
      final withoutAny = device(connected: connected);
      expect(
        lastDisconnectedNote(DevicePresenceRecord.of(withoutAny), withoutAny),
        startsWith('No quedó registrado'),
      );
    });

    test('a device no longer current: nothing said about now', () {
      final value = device(
        isOnline: true,
        connected: connected,
        disconnected: older,
      );
      expect(lastConnectedNote(null, value), isNot(contains('actual')));
      expect(lastDisconnectedNote(null, value), isNot(contains('ahora')));
    });

    test('the tooltip carries both dates', () {
      expect(
        devicePresenceDetails(
          argentina,
          device(connected: connected, disconnected: disconnected),
        ),
        'Última conexión: 10/12/2026 09:35\n'
        'Última desconexión detectada: 10/12/2026 10:02',
      );
    });
  });

  group('a tablet through the scenarios of the backend', () {
    test('10-12. first connection, disconnection, reconnection, second '
        'socket, old socket closed, crash, orderly stop', () {
      String row(Device value) => devicePresenceSummary(argentina, value);

      // Registered, never connected.
      var value = device();
      expect(row(value), 'Última conexión: No disponible');

      // First connection.
      final c1 = DateTime.utc(2026, 12, 10, 12, 0);
      value = device(isOnline: true, connected: c1);
      expect(row(value), 'Última conexión: 10/12/2026 09:00');

      // 12. Disconnection.
      final d1 = DateTime.utc(2026, 12, 10, 12, 10);
      value = device(connected: c1, disconnected: d1);
      expect(row(value), 'Última desconexión detectada: 10/12/2026 09:10');

      // 10. Reconnection: the last connection moves, the old disconnection
      // stays as history.
      final c2 = DateTime.utc(2026, 12, 10, 12, 20);
      value = device(isOnline: true, connected: c2, disconnected: d1);
      expect(row(value), 'Última conexión: 10/12/2026 09:20');
      expect(
        lastDisconnectedNote(DevicePresenceRecord.of(value), value),
        startsWith('Desconexión anterior'),
      );

      // 11. A second socket while online: the connection moves again, the
      // device never left, no disconnection appears.
      final c3 = DateTime.utc(2026, 12, 10, 12, 25);
      value = device(isOnline: true, connected: c3, disconnected: d1);
      expect(row(value), 'Última conexión: 10/12/2026 09:25');

      // The old socket closes while the new one stays: the backend writes
      // nothing, so the device reads the same.
      expect(
        row(device(isOnline: true, connected: c3, disconnected: d1)),
        row(value),
      );

      // Crash with the device connected, then a restart: OFFLINE, and no end
      // recorded for that presence.
      value = device(connected: c3, disconnected: d1);
      expect(
        row(value),
        'Última conexión: 10/12/2026 09:25 · desconexión no registrada',
      );

      // It reconnects to the new process, then an orderly stop closes it.
      final c4 = DateTime.utc(2026, 12, 10, 13, 0);
      final d2 = DateTime.utc(2026, 12, 10, 13, 5);
      value = device(connected: c4, disconnected: d2);
      expect(row(value), 'Última desconexión detectada: 10/12/2026 10:05');
    });
  });

  group('26. no authority from the dates', () {
    test('a recent connection does not make an offline device takeable', () {
      final entry = DeviceBoardEntry(
        device: device(
          connected: DateTime.utc(2026, 12, 10, 12, 0),
          disconnected: DateTime.utc(2026, 12, 9),
        ),
        assistance: DeviceAssistance.waiting,
        request: buildSupportRequest(isDeviceOnline: false),
      );
      expect(entry.isOnline, isFalse);
      expect(entry.canTakeRequest, isFalse);
    });

    test('a newer disconnection does not make an online device offline', () {
      final entry = DeviceBoardEntry(
        device: device(
          isOnline: true,
          connected: DateTime.utc(2026, 12, 9),
          disconnected: DateTime.utc(2026, 12, 10, 12, 0),
        ),
        assistance: DeviceAssistance.waiting,
        request: buildSupportRequest(),
      );
      expect(entry.isOnline, isTrue);
      expect(entry.canTakeRequest, isTrue);
      expect(entry.action, DeviceBoardAction.takeRequest);
    });

    test('no date ever produces an action by itself', () {
      final entry = DeviceBoardEntry(
        device: device(
          isOnline: true,
          connected: DateTime.utc(2026, 12, 10, 12, 0),
        ),
      );
      expect(entry.action, DeviceBoardAction.none);
      // Same entry as one without dates, apart from the dates.
      expect(
        DeviceBoardEntry(device: device(isOnline: true)).action,
        entry.action,
      );
    });
  });
}
