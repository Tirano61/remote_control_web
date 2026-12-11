import '../../../features/devices/domain/entities/device.dart';
import '../../../features/remote_session_history/domain/time/local_calendar.dart';
import '../../../features/remote_session_history/presentation/format/history_labels.dart';

/// How the board and the device detail put the persisted presence timestamps
/// of `GET /devices` (`lastConnectedAt`, `lastDisconnectedAt`) into words.
///
/// One place, so the row and the detail can never word or format the same
/// device differently. Presence itself stays [Device.isOnline]: nothing here
/// decides whether a device is connected, and nothing here enables or disables
/// an action. The timestamps only describe the past.
///
/// No relative time ("hace 5 minutos"): a fixed date needs no timer to stay
/// true.

/// Shown for a timestamp the backend did not send or sent as `null`.
const String kPresenceTimestampUnavailable = 'No disponible';

const String kLastConnectedLabel = 'Última conexión';

const String kLastDisconnectedLabel = 'Última desconexión detectada';

/// `10/12/2026 09:35` on the technician's clock, or [kPresenceTimestampUnavailable].
///
/// The same formatter as every other date of the detail.
String presenceTimestampLabel(LocalCalendar calendar, DateTime? instant) =>
    instant == null
    ? kPresenceTimestampUnavailable
    : historyDateTimeLabel(calendar, instant);

/// What the two timestamps say about a device, read next to its current
/// presence — the table of `ENDPOINTS.md` → *Presence timestamps*.
enum DevicePresenceRecord {
  /// OFFLINE and neither timestamp recorded: it never connected since the
  /// backend stores them (or the backend does not send them).
  none,

  /// ONLINE now. `lastConnectedAt` is the most recently accepted socket, not
  /// necessarily the start of the current connection.
  online,

  /// OFFLINE, and the end of its last presence was recorded: the
  /// disconnection is not older than the last connection.
  offlineEndRecorded,

  /// OFFLINE, but the end of its last presence was **not** recorded (the
  /// backend stopped without closing the sockets): `lastDisconnectedAt` is
  /// missing or older than `lastConnectedAt`. When it left is unknown.
  offlineEndNotRecorded;

  /// The record of [device]. [Device.isOnline] decides ONLINE / OFFLINE; the
  /// timestamps only qualify it.
  static DevicePresenceRecord of(Device device) {
    if (device.isOnline) return online;
    final connected = device.lastConnectedAt;
    final disconnected = device.lastDisconnectedAt;
    if (connected == null && disconnected == null) return none;
    if (disconnected != null &&
        (connected == null || !disconnected.isBefore(connected))) {
      return offlineEndRecorded;
    }
    return offlineEndNotRecorded;
  }
}

/// The one line of the board row: the timestamp that matters for the current
/// presence — the last connection while ONLINE, the detected disconnection
/// while OFFLINE.
///
/// A disconnection older than the last connection is never presented as the
/// latest one: the row then says the end was not recorded.
String devicePresenceSummary(LocalCalendar calendar, Device device) {
  String at(DateTime? instant) => presenceTimestampLabel(calendar, instant);
  return switch (DevicePresenceRecord.of(device)) {
    DevicePresenceRecord.online ||
    DevicePresenceRecord.none =>
      '$kLastConnectedLabel: ${at(device.lastConnectedAt)}',
    DevicePresenceRecord.offlineEndRecorded =>
      '$kLastDisconnectedLabel: ${at(device.lastDisconnectedAt)}',
    DevicePresenceRecord.offlineEndNotRecorded =>
      '$kLastConnectedLabel: ${at(device.lastConnectedAt)} · '
          'desconexión no registrada',
  };
}

/// Both timestamps, one per line: the tooltip of the board row.
String devicePresenceDetails(LocalCalendar calendar, Device device) =>
    '$kLastConnectedLabel: '
    '${presenceTimestampLabel(calendar, device.lastConnectedAt)}\n'
    '$kLastDisconnectedLabel: '
    '${presenceTimestampLabel(calendar, device.lastDisconnectedAt)}';

/// Explanation under *Última conexión* in the detail.
///
/// [record] is `null` when the detail shows a device that is no longer
/// current (it left the list, or the list could not be read): then nothing is
/// said about "now".
String lastConnectedNote(DevicePresenceRecord? record, Device device) {
  if (device.lastConnectedAt == null) {
    return 'El servidor no tiene registrada ninguna conexión de este '
        'dispositivo.';
  }
  if (record == DevicePresenceRecord.online) {
    return 'Última conexión aceptada por el servidor. Con el dispositivo '
        'conectado puede ser posterior al inicio de la conexión actual.';
  }
  return 'Última conexión aceptada por el servidor.';
}

/// Explanation under *Última desconexión detectada* in the detail.
///
/// An old disconnection is labelled as such: it is never presented as the
/// current one.
String lastDisconnectedNote(DevicePresenceRecord? record, Device device) {
  final disconnected = device.lastDisconnectedAt;
  switch (record) {
    case DevicePresenceRecord.online:
      return disconnected == null
          ? 'El servidor no tiene registrada ninguna desconexión.'
          : 'Desconexión anterior: el dispositivo está conectado ahora.';
    case DevicePresenceRecord.offlineEndRecorded:
      return 'Momento en que el servidor detectó la desconexión; la pérdida '
          'real de conexión puede ser unos segundos anterior.';
    case DevicePresenceRecord.offlineEndNotRecorded:
      return disconnected == null
          ? 'No quedó registrado cuándo terminó la última conexión (por '
                'ejemplo, el servidor se detuvo sin cerrarla).'
          : 'Anterior a la última conexión: no quedó registrado cuándo '
                'terminó la última (por ejemplo, el servidor se detuvo sin '
                'cerrarla).';
    case DevicePresenceRecord.none:
      return 'El servidor no tiene registrada ninguna desconexión.';
    case null:
      return disconnected == null
          ? 'El servidor no tenía registrada ninguna desconexión.'
          : 'Desconexión detectada por el servidor, según los últimos datos '
                'recibidos.';
  }
}
