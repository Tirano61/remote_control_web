import '../entities/device.dart';

/// Whether [device] matches what a technician typed to find it.
///
/// Matches name, alias, `publicId`, model and manufacturer, ignoring case and
/// accents (`nandu` finds *Ñandú*). The `publicId` also matches without its
/// separators, so `132491` finds `132-491-092` — it is the number a user reads
/// out over the phone. Text that mixes letters and digits is not reduced to
/// its digits.
///
/// Empty text matches every device. Shared by the device board and the
/// history's device filter, so both find a tablet the same way.
bool deviceMatchesText(Device device, String text) {
  final needle = normalizeDeviceSearchText(text);
  if (needle.isEmpty) return true;

  final haystack = [
    device.name,
    device.alias,
    device.publicId,
    device.model,
    device.manufacturer,
  ].whereType<String>().map(normalizeDeviceSearchText);
  if (haystack.any((value) => value.contains(needle))) return true;

  final digits = _digitsOnly(needle);
  return digits.isNotEmpty &&
      digits.length == needle.replaceAll(_separators, '').length &&
      _digitsOnly(device.publicId).contains(digits);
}

final RegExp _separators = RegExp(r'[\s\-.]');
final RegExp _nonDigits = RegExp(r'\D');

String _digitsOnly(String value) => value.replaceAll(_nonDigits, '');

/// Trimmed, lower case and without accents: what [deviceMatchesText]
/// compares. Empty means "no search".
String normalizeDeviceSearchText(String value) {
  final lower = value.trim().toLowerCase();
  final buffer = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_accents[char] ?? char);
  }
  return buffer.toString();
}

const Map<String, String> _accents = {
  'á': 'a',
  'à': 'a',
  'ä': 'a',
  'â': 'a',
  'é': 'e',
  'è': 'e',
  'ë': 'e',
  'ê': 'e',
  'í': 'i',
  'ì': 'i',
  'ï': 'i',
  'î': 'i',
  'ó': 'o',
  'ò': 'o',
  'ö': 'o',
  'ô': 'o',
  'ú': 'u',
  'ù': 'u',
  'ü': 'u',
  'û': 'u',
  'ñ': 'n',
};
