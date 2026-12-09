import '../domain/time/local_calendar.dart';

/// `2026-12-01T00:00:00-03:00`: RFC 3339 with an explicit numeric offset, the
/// only date format `GET /remote-sessions/history` accepts.
///
/// The clock fields are those of [value]'s instant seen at its own offset, so
/// the string and the instant always denote the same moment. Whole seconds
/// only: the filters are day boundaries.
String formatRfc3339(ZonedInstant value) {
  final wall = value.instant.add(value.offset);
  String two(int n) => n.toString().padLeft(2, '0');
  final year = wall.year.toString().padLeft(4, '0');
  final minutes = value.offset.inMinutes;
  final sign = minutes < 0 ? '-' : '+';
  final absolute = minutes.abs();
  return '$year-${two(wall.month)}-${two(wall.day)}'
      'T${two(wall.hour)}:${two(wall.minute)}:${two(wall.second)}'
      '$sign${two(absolute ~/ 60)}:${two(absolute % 60)}';
}
