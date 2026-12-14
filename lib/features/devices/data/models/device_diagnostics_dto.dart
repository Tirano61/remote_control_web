import '../../domain/entities/device_diagnostics.dart';

/// Maps the `diagnostics` object of the device payload (BACKEND Prompt 41,
/// `docs/backend/ENDPOINTS.md` → *Device diagnostics*) into
/// [DeviceDiagnostics].
///
/// Diagnostics are descriptive, so nothing here can make a device — let alone
/// the whole list — unreadable:
///
/// * an absent property (a backend that predates them), `null` (the tablet
///   never published) or anything that is not a JSON object is `null`;
/// * inside the object every field is read on its own: a value that does not
///   meet the contract is `null` ("not available") and the other fields are
///   kept. Nothing is converted or guessed: `"78"` is not a battery level,
///   `"true"` or `1` is not a boolean, a level outside 0–100 is not clamped,
///   and a missing level or charging state never becomes `0` or `false`.
class DeviceDiagnosticsDto {
  const DeviceDiagnosticsDto._();

  /// Longest `appVersion` the backend accepts.
  static const int maxAppVersionLength = 64;

  static DeviceDiagnostics? fromJson(Object? json) {
    if (json is! Map) return null;
    return DeviceDiagnostics(
      appVersion: _appVersion(json['appVersion']),
      appBuildNumber: _appBuildNumber(json['appBuildNumber']),
      batteryLevel: _batteryLevel(json['batteryLevel']),
      isCharging: _isCharging(json['isCharging']),
      reportedAt: _reportedAt(json['reportedAt']),
    );
  }

  /// One-line printable text, 1–64 characters.
  ///
  /// Control and format characters — bidi overrides and zero-width characters
  /// included — and line separators are refused rather than shown: the
  /// backend never stores them, and on screen they could make a version read
  /// as another one.
  static String? _appVersion(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    if (text.isEmpty || text.length > maxAppVersionLength) return null;
    if (_unprintable.hasMatch(text)) return null;
    return text;
  }

  /// 1–32 characters from `0-9 A-Z a-z . _ + -`, as a string: a JSON number
  /// is not a build number of this contract.
  static String? _appBuildNumber(Object? value) {
    if (value is! String) return null;
    return _buildNumber.hasMatch(value) ? value : null;
  }

  /// An integer 0–100.
  ///
  /// Read as a `num` with no fractional part, so `78` reads the same on the
  /// VM and in the browser, where JSON numbers are all doubles; `78.5` is
  /// refused.
  static int? _batteryLevel(Object? value) {
    if (value is! num || !value.isFinite) return null;
    if (value != value.truncateToDouble()) return null;
    final level = value.toInt();
    return level < 0 || level > 100 ? null : level;
  }

  static bool? _isCharging(Object? value) => value is bool ? value : null;

  /// An ISO 8601 instant, kept as sent (UTC); converting it to local time is
  /// the presentation's job. Never `null` in a valid object, but if it is or
  /// cannot be read, the readings are still shown — without a date.
  static DateTime? _reportedAt(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;

  static final RegExp _unprintable = RegExp(
    r'[\p{C}\p{Zl}\p{Zp}]',
    unicode: true,
  );

  static final RegExp _buildNumber = RegExp(r'^[0-9A-Za-z._+\-]{1,32}$');
}
