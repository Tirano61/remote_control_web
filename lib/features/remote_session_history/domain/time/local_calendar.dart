import 'package:equatable/equatable.dart';

/// A day of the calendar, without time and without a time zone.
///
/// The date filters of the history are picked as days ("from 1 to 7
/// December"), in the technician's local calendar. Turning them into instants
/// is [LocalCalendar]'s job, never a `Duration(hours: 24)` addition: a day is
/// not always 24 hours long.
class CalendarDay extends Equatable implements Comparable<CalendarDay> {
  const CalendarDay(this.year, this.month, this.day);

  /// The calendar day of a wall-clock value (its date fields, as they are).
  factory CalendarDay.ofWallClock(DateTime wallClock) =>
      CalendarDay(wallClock.year, wallClock.month, wallClock.day);

  final int year;
  final int month;
  final int day;

  /// The following day, month and year rollover included.
  CalendarDay next() {
    final value = DateTime.utc(year, month, day + 1);
    return CalendarDay(value.year, value.month, value.day);
  }

  bool isBefore(CalendarDay other) => compareTo(other) < 0;

  bool isAfter(CalendarDay other) => compareTo(other) > 0;

  /// The day as a date-only `DateTime` (local, midnight), for date pickers.
  DateTime toPickerDate() => DateTime(year, month, day);

  @override
  int compareTo(CalendarDay other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return day.compareTo(other.day);
  }

  @override
  List<Object?> get props => [year, month, day];

  @override
  String toString() =>
      '$year-${month.toString().padLeft(2, '0')}-'
      '${day.toString().padLeft(2, '0')}';
}

/// An instant together with the UTC offset it must be written with.
///
/// The backend wants RFC 3339 with an explicit offset. Sending the
/// technician's own offset (`2026-12-01T00:00:00-03:00`) rather than `Z`
/// keeps the request readable as the local midnight it means.
class ZonedInstant extends Equatable {
  ZonedInstant(DateTime instant, this.offset) : instant = instant.toUtc();

  /// The moment, in UTC.
  final DateTime instant;

  /// The offset of the local time zone at that moment.
  final Duration offset;

  @override
  List<Object?> get props => [instant, offset];

  @override
  String toString() => 'ZonedInstant($instant, offset: $offset)';
}

/// The technician's local calendar: where a day starts, and how an instant
/// sent by the backend (UTC) reads on the technician's clock.
///
/// It is a port so that tests can pin a time zone — including one with a
/// daylight saving change — instead of depending on the machine running them.
abstract interface class LocalCalendar {
  /// The instant [day] starts in the local time zone (its local midnight).
  ZonedInstant startOfDay(CalendarDay day);

  /// [instant] as a wall-clock value: its fields are local time.
  DateTime wallClock(DateTime instant);

  /// The local UTC offset at [instant].
  Duration offsetAt(DateTime instant);
}

/// The browser's own time zone, as Dart sees it.
class SystemLocalCalendar implements LocalCalendar {
  const SystemLocalCalendar();

  @override
  ZonedInstant startOfDay(CalendarDay day) {
    // `DateTime(y, m, d)` is local midnight, resolved by the platform with
    // the offset in force on that very day.
    final local = DateTime(day.year, day.month, day.day);
    return ZonedInstant(local, local.timeZoneOffset);
  }

  @override
  DateTime wallClock(DateTime instant) => instant.toLocal();

  @override
  Duration offsetAt(DateTime instant) => instant.toLocal().timeZoneOffset;
}

/// `UTC−03:00`, `UTC+05:30`, `UTC` — how an offset is named on screen.
String utcOffsetLabel(Duration offset) {
  if (offset == Duration.zero) return 'UTC';
  final sign = offset.isNegative ? '−' : '+';
  final minutes = offset.inMinutes.abs();
  final hh = (minutes ~/ 60).toString().padLeft(2, '0');
  final mm = (minutes % 60).toString().padLeft(2, '0');
  return 'UTC$sign$hh:$mm';
}
