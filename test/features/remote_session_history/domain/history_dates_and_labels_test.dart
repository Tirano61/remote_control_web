import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_ended_by.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/remote_session_history/data/rfc3339.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_filters.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_page.dart';
import 'package:remote_control_web/features/remote_session_history/domain/time/local_calendar.dart';
import 'package:remote_control_web/features/remote_session_history/presentation/format/history_labels.dart';

import '../../../support/history_test_doubles.dart';

/// The backend's date-time rule: RFC 3339 with an explicit offset.
final RegExp backendDateTime = RegExp(
  r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?(Z|[+-]\d{2}:\d{2})$',
);

void main() {
  const buenosAires = FixedOffsetLocalCalendar(Duration(hours: -3));
  const kolkata = FixedOffsetLocalCalendar(Duration(hours: 5, minutes: 30));
  const utc = FixedOffsetLocalCalendar(Duration.zero);

  String from(RemoteSessionHistoryFilters filters, LocalCalendar calendar) =>
      formatRfc3339(filters.instantRange(calendar).dateFrom!);
  String to(RemoteSessionHistoryFilters filters, LocalCalendar calendar) =>
      formatRfc3339(filters.instantRange(calendar).dateTo!);

  group('date filters', () {
    test('dateFrom is the local midnight of the first day, inclusive', () {
      const filters = RemoteSessionHistoryFilters(
        fromDay: CalendarDay(2026, 12, 1),
      );

      expect(from(filters, buenosAires), '2026-12-01T00:00:00-03:00');
      expect(
        filters.instantRange(buenosAires).dateFrom!.instant,
        DateTime.utc(2026, 12, 1, 3),
      );
      expect(filters.instantRange(buenosAires).dateTo, isNull);
    });

    test('dateTo is the start of the day after the last one (exclusive)', () {
      const filters = RemoteSessionHistoryFilters(
        toDay: CalendarDay(2026, 12, 7),
      );

      expect(to(filters, buenosAires), '2026-12-08T00:00:00-03:00');
      expect(filters.instantRange(buenosAires).dateFrom, isNull);
    });

    test('one single day is a 24 hour half-open range', () {
      const day = CalendarDay(2026, 12, 9);
      const filters = RemoteSessionHistoryFilters(fromDay: day, toDay: day);
      final range = filters.instantRange(buenosAires);

      expect(
        range.dateTo!.instant.difference(range.dateFrom!.instant),
        const Duration(hours: 24),
      );
      expect(filters.isValid, isTrue);
    });

    test('the last day of a month and of a year roll over', () {
      expect(
        to(
          const RemoteSessionHistoryFilters(toDay: CalendarDay(2026, 2, 28)),
          utc,
        ),
        '2026-03-01T00:00:00+00:00',
      );
      expect(
        to(
          const RemoteSessionHistoryFilters(toDay: CalendarDay(2026, 12, 31)),
          buenosAires,
        ),
        '2027-01-01T00:00:00-03:00',
      );
    });

    test('a half-hour zone keeps its minutes in the offset', () {
      const filters = RemoteSessionHistoryFilters(
        fromDay: CalendarDay(2026, 12, 1),
      );

      expect(from(filters, kolkata), '2026-12-01T00:00:00+05:30');
      expect(
        filters.instantRange(kolkata).dateFrom!.instant,
        DateTime.utc(2026, 11, 30, 18, 30),
      );
    });

    test('a daylight saving change: each bound uses its own offset', () {
      // A zone moving from -03:00 to -02:00 at 2026-10-04T03:00Z.
      final calendar = SwitchingOffsetLocalCalendar(
        changeAt: DateTime.utc(2026, 10, 4, 3),
        before: const Duration(hours: -3),
        after: const Duration(hours: -2),
      );
      const filters = RemoteSessionHistoryFilters(
        fromDay: CalendarDay(2026, 10, 1),
        toDay: CalendarDay(2026, 10, 10),
      );

      expect(from(filters, calendar), '2026-10-01T00:00:00-03:00');
      expect(to(filters, calendar), '2026-10-11T00:00:00-02:00');
    });

    test('every bound matches the backend format', () {
      const filters = RemoteSessionHistoryFilters(
        fromDay: CalendarDay(2026, 1, 5),
        toDay: CalendarDay(2026, 1, 6),
      );
      for (final calendar in [buenosAires, kolkata, utc]) {
        expect(from(filters, calendar), matches(backendDateTime));
        expect(to(filters, calendar), matches(backendDateTime));
      }
    });

    test('the system calendar sends the browser offset of that very day', () {
      const calendar = SystemLocalCalendar();
      final start = calendar.startOfDay(const CalendarDay(2026, 7, 1));
      final local = DateTime(2026, 7, 1);

      expect(start.instant, local.toUtc());
      expect(start.offset, local.timeZoneOffset);
      expect(formatRfc3339(start), matches(backendDateTime));
    });
  });

  group('invalid ranges', () {
    test('"Hasta" before "Desde" is refused before any request', () {
      const filters = RemoteSessionHistoryFilters(
        fromDay: CalendarDay(2026, 12, 9),
        toDay: CalendarDay(2026, 12, 8),
      );

      expect(filters.isValid, isFalse);
      expect(filters.validationMessage, contains('no puede ser anterior'));
    });

    test('an open range on either side is valid', () {
      expect(
        const RemoteSessionHistoryFilters(
          fromDay: CalendarDay(2026, 12, 9),
        ).isValid,
        isTrue,
      );
      expect(
        const RemoteSessionHistoryFilters(
          toDay: CalendarDay(2026, 12, 9),
        ).isValid,
        isTrue,
      );
    });

    test('the default listing is CLOSED with nothing else', () {
      const filters = RemoteSessionHistoryFilters();
      expect(filters.status, RemoteSessionStatus.closed);
      expect(filters.isDefault, isTrue);
      expect(
        filters.copyWith(status: RemoteSessionStatus.active).isDefault,
        isFalse,
      );
    });

    test('CONNECTING and ACTIVE are separate options', () {
      expect(RemoteSessionHistoryFilters.selectableStatuses, [
        RemoteSessionStatus.closed,
        RemoteSessionStatus.active,
        RemoteSessionStatus.connecting,
      ]);
      expect(
        historyStatusFilterLabel(RemoteSessionStatus.active),
        isNot(historyStatusFilterLabel(RemoteSessionStatus.connecting)),
      );
    });
  });

  group('time zone on screen', () {
    test('a backend UTC instant is shown on the local clock', () {
      final instant = DateTime.utc(2026, 12, 9, 2, 30, 15);

      expect(historyDateTimeLabel(buenosAires, instant), '08/12/2026 23:30');
      expect(historyDateTimeLabel(kolkata, instant), '09/12/2026 08:00');
      expect(
        historyPreciseDateTimeLabel(buenosAires, instant),
        '08/12/2026 23:30:15 (UTC−03:00)',
      );
    });

    test('offset labels', () {
      expect(utcOffsetLabel(Duration.zero), 'UTC');
      expect(utcOffsetLabel(const Duration(hours: -3)), 'UTC−03:00');
      expect(
        utcOffsetLabel(const Duration(hours: 5, minutes: 30)),
        'UTC+05:30',
      );
    });
  });

  group('duration', () {
    test('seconds', () {
      expect(formatActiveDuration(0), '0 s');
      expect(formatActiveDuration(45), '45 s');
      expect(formatActiveDuration(59), '59 s');
    });

    test('minutes', () {
      expect(formatActiveDuration(60), '1 min');
      expect(formatActiveDuration(200), '3 min 20 s');
      expect(formatActiveDuration(900), '15 min');
      expect(formatActiveDuration(3599), '59 min 59 s');
    });

    test('hours', () {
      expect(formatActiveDuration(3600), '1 h');
      expect(formatActiveDuration(4320), '1 h 12 min');
      expect(formatActiveDuration(4359), '1 h 12 min');
      expect(formatActiveDuration(27 * 3600 + 60), '27 h 1 min');
    });

    test('null is explained, never shown as zero', () {
      final neverConnected = buildHistoryEntry(
        connected: false,
        activeDurationSeconds: null,
        endedBy: RemoteSessionEndedBy.device,
      );
      final live = buildHistoryEntry(
        status: RemoteSessionStatus.active,
        activeDurationSeconds: null,
      );
      final unexplained = buildHistoryEntry(activeDurationSeconds: null);

      expect(activeDurationLabel(neverConnected), kNeverConnectedLabel);
      expect(activeDurationLabel(live), kStillRunningLabel);
      expect(activeDurationLabel(unexplained), kDurationUnavailableLabel);
      for (final entry in [neverConnected, live, unexplained]) {
        expect(activeDurationLabel(entry), isNot(contains('0')));
      }
    });

    test('the backend value is used as it is', () {
      expect(
        activeDurationLabel(buildHistoryEntry(activeDurationSeconds: 1034)),
        '17 min 14 s',
      );
    });
  });

  group('closed by', () {
    test('TECHNICIAN, DEVICE and SYSTEM', () {
      expect(endedByLabel(RemoteSessionEndedBy.technician), 'Técnico');
      expect(endedByLabel(RemoteSessionEndedBy.device), 'Dispositivo');
      expect(endedByLabel(RemoteSessionEndedBy.system), 'Sistema');
    });

    test('a live session has no closing actor; an unknown one says so', () {
      expect(endedByLabel(null), '—');
      expect(
        endedByLabel(RemoteSessionEndedBy.fromWire('LATER')),
        'Desconocido',
      );
    });

    test('SYSTEM is honest about the missing reason', () {
      expect(kSystemCloseNote, contains('no registra el motivo'));
    });
  });

  group('page', () {
    test('first, middle and last page', () {
      final first = buildHistoryPage(
        buildHistoryEntries(20),
        page: 1,
        total: 45,
      );
      final middle = buildHistoryPage(
        buildHistoryEntries(20, offset: 20),
        page: 2,
        total: 45,
      );
      final last = buildHistoryPage(
        buildHistoryEntries(5, offset: 40),
        page: 3,
        total: 45,
      );

      expect([first.hasPrevious, first.hasNext], [false, true]);
      expect([middle.hasPrevious, middle.hasNext], [true, true]);
      expect([last.hasPrevious, last.hasNext], [true, false]);
      expect([last.firstRowNumber, last.lastRowNumber], [41, 45]);
      expect(last.totalPages, 3);
    });

    test('a page past the last one is out of range, not empty history', () {
      const beyond = RemoteSessionHistoryPage(
        items: [],
        page: 4,
        limit: 20,
        total: 45,
        totalPages: 3,
      );
      const empty = RemoteSessionHistoryPage(
        items: [],
        page: 1,
        limit: 20,
        total: 0,
        totalPages: 0,
      );

      expect(beyond.isBeyondLastPage, isTrue);
      expect(beyond.lastPage, 3);
      expect(empty.isBeyondLastPage, isFalse);
      expect(empty.lastPage, 1);
    });
  });
}
