import 'package:equatable/equatable.dart';

/// The last basic diagnostics **the tablet itself** published
/// (`POST /device/diagnostics`), as the backend stores them and returns them
/// in the `diagnostics` object of `GET /devices` / `GET /devices/:id`.
///
/// Descriptive only: none of these values authorizes, enables or disables
/// anything in the console. They are written by the Android app with its own
/// Device JWT; the web console only reads them and never edits them.
///
/// Every field is nullable, and `null` means "the backend has no value for
/// it" — never reported, or unreadable in the response. In particular a
/// missing [batteryLevel] is not `0` and a missing [isCharging] is not
/// `false`.
///
/// Each field is the last value received **for that field**: a partial
/// publication only replaces what it carried, so the values do not
/// necessarily come from the same reading.
class DeviceDiagnostics extends Equatable {
  const DeviceDiagnostics({
    this.appVersion,
    this.appBuildNumber,
    this.batteryLevel,
    this.isCharging,
    this.reportedAt,
  });

  /// Version of the installed app as Android reported it (`versionName`),
  /// e.g. `1.4.8`. Not the top-level `Device.appVersion`, which is the version
  /// declared at activation or edited by a technician.
  final String? appVersion;

  /// Build number of the installed app, as text (`versionCode` on Android),
  /// e.g. `48`. Never compared numerically.
  final String? appBuildNumber;

  /// Battery percentage, 0–100.
  final int? batteryLevel;

  /// `true`: Android reported CHARGING. `false`: Android reported a known
  /// state other than CHARGING — the tablet may still be plugged in (FULL,
  /// NOT_CHARGING). It never means "no charger".
  final bool? isCharging;

  /// When the backend **received and accepted** the last publication, on the
  /// backend's clock (UTC). Not the tablet's clock, and not a sign that the
  /// tablet is connected now — `Device.isOnline` is.
  final DateTime? reportedAt;

  /// Whether at least one of the four readings is known.
  bool get hasReadings =>
      appVersion != null ||
      appBuildNumber != null ||
      batteryLevel != null ||
      isCharging != null;

  @override
  List<Object?> get props => [
    appVersion,
    appBuildNumber,
    batteryLevel,
    isCharging,
    reportedAt,
  ];

  @override
  String toString() =>
      'DeviceDiagnostics(appVersion: $appVersion, '
      'appBuildNumber: $appBuildNumber, batteryLevel: $batteryLevel, '
      'isCharging: $isCharging, reportedAt: $reportedAt)';
}
