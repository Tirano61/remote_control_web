/// The `alias` of any response that shows a device: the name the person using
/// the tablet gave it, or `null` when it has none.
///
/// Every one of them carries the current value. Absent, blank or of another
/// type is no alias: it is descriptive, and never a reason to drop a device.
String? deviceAliasFromJson(Object? value) {
  final alias = value is String ? value.trim() : '';
  return alias.isEmpty ? null : alias;
}
