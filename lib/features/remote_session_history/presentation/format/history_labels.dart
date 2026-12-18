import '../../../remote_session/domain/entities/remote_session_ended_by.dart';
import '../../../remote_session/domain/entities/remote_session_status.dart';
import '../../domain/entities/remote_session_history_entry.dart';
import '../../domain/time/local_calendar.dart';

/// `45 s`, `3 min 20 s`, `1 h 12 min`.
///
/// Seconds are dropped from an hour on: nobody reads an assistance of more
/// than an hour to the second. `0 s` is a real, if very short, connection.
String formatActiveDuration(int seconds) {
  final value = seconds < 0 ? 0 : seconds;
  if (value < 60) return '$value s';
  if (value < 3600) {
    final minutes = value ~/ 60;
    final rest = value % 60;
    return rest == 0 ? '$minutes min' : '$minutes min $rest s';
  }
  final hours = value ~/ 3600;
  final minutes = (value % 3600) ~/ 60;
  return minutes == 0 ? '$hours h' : '$hours h $minutes min';
}

/// Shown when a session was closed before it ever was `ACTIVE`.
const String kNeverConnectedLabel = 'No llegó a conectarse';

/// Shown for a live session, which has no end yet.
const String kStillRunningLabel = 'En curso';

/// Shown when the backend gave no duration and the reason is not one of the
/// documented ones.
const String kDurationUnavailableLabel = 'No disponible';

/// The effective control time of [entry], never a guessed one.
///
/// `null` is not zero: it is explained instead of shown as `0 min`.
String activeDurationLabel(RemoteSessionHistoryEntry entry) {
  final seconds = entry.activeDurationSeconds;
  if (seconds != null) return formatActiveDuration(seconds);
  if (entry.neverConnected) return kNeverConnectedLabel;
  if (entry.status.isLive) return kStillRunningLabel;
  return kDurationUnavailableLabel;
}

/// Who closed the session, in one word.
String endedByLabel(RemoteSessionEndedBy? endedBy) {
  if (endedBy == null) return '—';
  return switch (endedBy.wireValue) {
    'TECHNICIAN' => 'Técnico',
    'DEVICE' => 'Dispositivo',
    'SYSTEM' => 'Sistema',
    _ => 'Desconocido',
  };
}

/// The honest limit of a `SYSTEM` close: the backend stores who closed, not
/// why.
const String kSystemCloseNote =
    'Cierre automático del servidor. El servidor no registra el motivo '
    'concreto (tiempo máximo, ausencia del dispositivo, reinicio o '
    'revocación de la cuenta), así que no puede mostrarse.';

/// Status of a history row.
String historyStatusLabel(RemoteSessionStatus status) =>
    switch (status.wireValue) {
      'CLOSED' => 'Finalizada',
      'ACTIVE' => 'Activa',
      'CONNECTING' => 'Conectando',
      _ => status.wireValue.isEmpty ? 'Desconocido' : status.wireValue,
    };

/// Option of the status filter.
String historyStatusFilterLabel(RemoteSessionStatus status) =>
    switch (status.wireValue) {
      'CLOSED' => 'Finalizadas',
      'ACTIVE' => 'Activas (ACTIVE)',
      'CONNECTING' => 'Conectando (CONNECTING)',
      _ => status.wireValue,
    };

String _two(int n) => n.toString().padLeft(2, '0');

/// `09/12/2026 07:00`, on the technician's clock.
String historyDateTimeLabel(LocalCalendar calendar, DateTime instant) {
  final wall = calendar.wallClock(instant);
  return '${_two(wall.day)}/${_two(wall.month)}/${wall.year} '
      '${_two(wall.hour)}:${_two(wall.minute)}';
}

/// `09/12/2026 07:00:12 (UTC−03:00)`, for the detail: precise enough to match
/// a log, and explicit about the zone.
String historyPreciseDateTimeLabel(LocalCalendar calendar, DateTime instant) {
  final wall = calendar.wallClock(instant);
  return '${_two(wall.day)}/${_two(wall.month)}/${wall.year} '
      '${_two(wall.hour)}:${_two(wall.minute)}:${_two(wall.second)} '
      '(${utcOffsetLabel(calendar.offsetAt(instant))})';
}

/// `09/12/2026`, for a picked day.
String calendarDayLabel(CalendarDay day) =>
    '${_two(day.day)}/${_two(day.month)}/${day.year}';

String assistanceCountLabel(int total) =>
    total == 1 ? '1 asistencia' : '$total asistencias';
