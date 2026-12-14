import '../../../features/devices/domain/entities/device.dart';
import '../../../features/devices/domain/entities/device_diagnostics.dart';
import '../../../features/remote_session_history/domain/time/local_calendar.dart';
import '../../../features/remote_session_history/presentation/format/history_labels.dart';

/// How the board and the device detail put the `diagnostics` of
/// `GET /devices` (BACKEND Prompt 41) into words.
///
/// One place, so the row and the detail can never word, format or classify
/// the same diagnostics differently. Every threshold here is presentation
/// only: nothing in this file decides presence, enables or disables an
/// action, or authorizes anything. A full battery, a recent report or an
/// installed version never makes a device controllable.
///
/// The age of a report is computed against the `now` the caller passes — the
/// moment the data arrived or the view was rebuilt. No timer refreshes it:
/// with the screen left open, a "recent" label stays as it was until the next
/// rebuild (a refresh, a presence event, navigating back).

/// Shown for a reading the backend does not have.
const String kDiagnosticsUnavailable = 'No disponible';

// -- Battery -----------------------------------------------------------------

/// Highest level shown as low battery (0–20 %).
const int kLowBatteryMaxLevel = 20;

/// Highest level shown as intermediate battery (21–50 %). Above it, 51–100 %,
/// the battery is shown as sufficient.
const int kIntermediateBatteryMaxLevel = 50;

/// Presentation band of a battery level.
enum BatteryLevelBand {
  /// 0–20 %.
  low,

  /// 21–50 %.
  intermediate,

  /// 51–100 %.
  sufficient;

  /// The band of [level], or `null` when the level is unknown. An unknown
  /// level is never placed in a band: it is not 0 %.
  static BatteryLevelBand? of(int? level) {
    if (level == null) return null;
    if (level <= kLowBatteryMaxLevel) return low;
    if (level <= kIntermediateBatteryMaxLevel) return intermediate;
    return sufficient;
  }

  /// Words for the band, so the level never depends on a colour alone.
  String get label => 'Batería $adjective';

  /// `baja`, `intermedia`, `suficiente`.
  String get adjective => switch (this) {
    low => 'baja',
    intermediate => 'intermedia',
    sufficient => 'suficiente',
  };
}

/// `78 %` — with a non-breaking space, so the sign never wraps alone — or
/// [kDiagnosticsUnavailable].
String batteryLevelLabel(int? level) =>
    level == null ? kDiagnosticsUnavailable : '$level %';

/// How many of the six bars of a battery icon [level] fills: 0 for 0 %, 6 for
/// 100 %. Proportional, so the icon itself says roughly how full it is.
int batteryBars(int level) => (level.clamp(0, 100) * 6 / 100).round();

// -- Charging ----------------------------------------------------------------

/// Exactly what Android reported, and no more:
///
/// * `true`: CHARGING;
/// * `false`: a known state other than CHARGING — the tablet may still be
///   plugged in (FULL, NOT_CHARGING), so it is never worded "sin cargador";
/// * `null`: unknown.
String chargingLabel(bool? isCharging) => switch (isCharging) {
  true => 'Cargando',
  false => 'No está cargando',
  null => kDiagnosticsUnavailable,
};

/// Why "No está cargando" does not mean unplugged.
const String kNotChargingNote =
    'Android no informó carga en curso. La tablet puede seguir conectada a '
    'la corriente, por ejemplo con la batería completa.';

// -- Installed version -------------------------------------------------------

/// `1.4.8 (48)`, `1.4.8`, `compilación 48`, or `null` when Android reported
/// neither. Never falls back to the declared `Device.appVersion`: a version
/// the tablet did not report is not presented as installed.
String? installedVersionLabel(DeviceDiagnostics? diagnostics) {
  final version = diagnostics?.appVersion;
  final build = diagnostics?.appBuildNumber;
  if (version != null && build != null) return '$version ($build)';
  if (version != null) return version;
  if (build != null) return 'compilación $build';
  return null;
}

/// How the version Android reported relates to the declared one
/// (`Device.appVersion`: activation, or a technician's edit).
enum AppVersionComparison {
  /// Neither is known.
  none,

  /// Only the declared one: what is installed is unknown.
  declaredOnly,

  /// Only the reported one.
  reportedOnly,

  /// Both, and they read the same.
  matchesDeclared,

  /// Both, and they differ. Not an error by itself: the app may simply have
  /// been updated after it was registered.
  differsFromDeclared;

  static AppVersionComparison of(Device device) {
    final reported = device.diagnostics?.appVersion;
    final declared = _declaredVersion(device);
    if (reported == null) return declared == null ? none : declaredOnly;
    if (declared == null) return reportedOnly;
    return reported == declared ? matchesDeclared : differsFromDeclared;
  }
}

/// The declared version, trimmed, or `null` when there is none.
String? _declaredVersion(Device device) {
  final value = device.appVersion?.trim();
  return value == null || value.isEmpty ? null : value;
}

/// Explanation under *Versión instalada* in the detail.
String installedVersionNote(Device device) {
  final declared = _declaredVersion(device);
  return switch (AppVersionComparison.of(device)) {
    AppVersionComparison.none => 'La tablet no informó su versión.',
    AppVersionComparison.declaredOnly =>
      'La tablet no informó su versión. La versión registrada ($declared) '
          'no está verificada por la tablet.',
    AppVersionComparison.reportedOnly => 'Informada por Android.',
    AppVersionComparison.matchesDeclared =>
      'Informada por Android. Coincide con la versión registrada.',
    AppVersionComparison.differsFromDeclared =>
      'Informada por Android. Versión registrada: $declared. La diferencia '
          'puede deberse a una actualización posterior al registro y no '
          'indica por sí sola un error.',
  };
}

// -- Age of the report -------------------------------------------------------

/// Up to this age a report is shown without any warning.
const Duration kDiagnosticsPossiblyOutdatedAfter = Duration(minutes: 15);

/// Beyond this age a report is shown as old.
const Duration kDiagnosticsOldAfter = Duration(hours: 24);

/// How far ahead of the console's clock a `reportedAt` can be and still be
/// read as "just now": the backend's clock and the browser's never agree to
/// the second.
const Duration kDiagnosticsClockSkewTolerance = Duration(minutes: 1);

/// How old the last report is, as far as the console can tell.
///
/// Informative only. An old report is not a fault — the tablet publishes
/// after connecting and when a value changes, and Android may stop or freeze
/// the app — and a recent one is not presence.
enum DiagnosticsFreshness {
  /// Received at most [kDiagnosticsPossiblyOutdatedAfter] ago.
  recent,

  /// Received more than [kDiagnosticsPossiblyOutdatedAfter] ago.
  possiblyOutdated,

  /// Received more than [kDiagnosticsOldAfter] ago.
  old,

  /// `reportedAt` is later than the console's clock, beyond the tolerance:
  /// the clocks disagree, and no age — let alone a negative one — is
  /// computed.
  aheadOfClock,

  /// No `reportedAt`.
  unknown;

  /// The freshness of [reportedAt] at [now]. Both are instants; their zones
  /// do not matter.
  static DiagnosticsFreshness of(DateTime? reportedAt, DateTime now) {
    if (reportedAt == null) return unknown;
    final age = now.difference(reportedAt);
    if (age.isNegative) {
      return -age <= kDiagnosticsClockSkewTolerance ? recent : aheadOfClock;
    }
    if (age > kDiagnosticsOldAfter) return old;
    if (age > kDiagnosticsPossiblyOutdatedAfter) return possiblyOutdated;
    return recent;
  }

  /// Whether the technician should be told about it.
  bool get isWarning => this != recent;

  /// The age, in the detail.
  String get label => switch (this) {
    recent => 'Reciente',
    possiblyOutdated => 'Diagnóstico posiblemente desactualizado',
    old => 'Diagnóstico antiguo',
    aheadOfClock || unknown => 'Antigüedad desconocida',
  };

  /// The age, in a board row; `null` when there is nothing to warn about.
  String? get shortLabel => switch (this) {
    recent => null,
    possiblyOutdated => 'Posiblemente desactualizado',
    old => 'Diagnóstico antiguo',
    aheadOfClock || unknown => 'Antigüedad desconocida',
  };

  /// Explanation under the age in the detail.
  String get note => switch (this) {
    recent =>
      'Recibido hace menos de 15 minutos. Se calcula al recibir o mostrar '
          'los datos; no avanza sola mientras la ficha queda abierta.',
    possiblyOutdated =>
      'Recibido hace más de 15 minutos: los valores pueden haber cambiado. '
          'La tablet publica al conectarse y cuando cambian la batería, la '
          'carga o la versión, y Android puede detener la app en segundo '
          'plano. No indica por sí solo una falla.',
    old =>
      'Recibido hace más de 24 horas: los valores pueden no reflejar el '
          'estado actual. No indica por sí solo una falla.',
    aheadOfClock =>
      'La fecha es posterior a la hora de este equipo: los relojes del '
          'servidor y del navegador no coinciden, así que no se calcula su '
          'antigüedad.',
    unknown => 'El servidor no informó cuándo recibió el diagnóstico.',
  };
}

// -- Report date -------------------------------------------------------------

const String kLastDiagnosticsLabel = 'Último diagnóstico';

/// `14/12/2026 09:00` on the technician's clock — the formatter of every other
/// date of the detail — or [kDiagnosticsUnavailable].
String diagnosticsReportedAtLabel(LocalCalendar calendar, DateTime? instant) =>
    instant == null
    ? kDiagnosticsUnavailable
    : historyDateTimeLabel(calendar, instant);

/// Explanation under *Último diagnóstico* in the detail.
///
/// [isCurrent] is `false` when the detail shows a device that is no longer in
/// the list (or the list could not be read): then nothing is said about its
/// presence now.
String diagnosticsReportedAtNote(Device device, {required bool isCurrent}) {
  const received =
      'Momento en que el servidor recibió el último diagnóstico. No indica '
      'que la tablet esté conectada ahora.';
  if (!isCurrent) return '$received Últimos datos conocidos.';
  if (!device.isOnline) {
    return '$received La tablet está desconectada: son los últimos valores '
        'que publicó.';
  }
  return received;
}

/// What ACTUALIZAR does and does not do for diagnostics.
const String kDiagnosticsRefreshHint =
    'ACTUALIZAR consulta el último diagnóstico guardado en el servidor; no '
    'pide a la tablet que mida ni envíe uno nuevo.';

/// Shown when the backend has no diagnostics for the device.
const String kNoDiagnosticsMessage =
    'El servidor no tiene ningún diagnóstico de esta tablet.';

const String kNoDiagnosticsNote =
    'La tablet lo publica al conectarse si su app lo admite; las versiones '
    'anteriores de la app no lo envían.';

// -- Board row ---------------------------------------------------------------

/// Whether a board row has anything to show: no line at all for a device
/// without diagnostics, or whose diagnostics carry none of the three values
/// the row shows.
bool hasRowDiagnostics(DeviceDiagnostics? diagnostics) =>
    diagnostics != null &&
    (diagnostics.batteryLevel != null ||
        diagnostics.isCharging != null ||
        installedVersionLabel(diagnostics) != null);

/// Everything the row shows and the detail would explain, one item per line:
/// the tooltip of the row's diagnostics line.
String diagnosticsRowTooltip(
  LocalCalendar calendar,
  DeviceDiagnostics diagnostics,
  DateTime now,
) {
  final freshness = DiagnosticsFreshness.of(diagnostics.reportedAt, now);
  return [
    'Diagnóstico Android',
    'Batería: ${batteryLevelLabel(diagnostics.batteryLevel)}',
    'Carga: ${chargingLabel(diagnostics.isCharging)}',
    'Versión instalada: '
        '${installedVersionLabel(diagnostics) ?? kDiagnosticsUnavailable}',
    '$kLastDiagnosticsLabel: '
        '${diagnosticsReportedAtLabel(calendar, diagnostics.reportedAt)}',
    if (freshness.isWarning) freshness.label,
  ].join('\n');
}

/// The diagnostics of a row for a screen reader, or `null` when the row shows
/// none. Only the known values, like the row itself.
String? diagnosticsSemanticSummary(
  DeviceDiagnostics? diagnostics,
  DateTime now,
) {
  if (diagnostics == null || !hasRowDiagnostics(diagnostics)) return null;
  final level = diagnostics.batteryLevel;
  final band = BatteryLevelBand.of(level);
  final version = installedVersionLabel(diagnostics);
  final freshness = DiagnosticsFreshness.of(diagnostics.reportedAt, now);
  return [
    if (level != null)
      'batería ${batteryLevelLabel(level)} (${band!.adjective})',
    if (diagnostics.isCharging != null)
      chargingLabel(diagnostics.isCharging).toLowerCase(),
    if (version != null) 'app $version',
    if (freshness.isWarning) freshness.label.toLowerCase(),
  ].join(', ');
}
