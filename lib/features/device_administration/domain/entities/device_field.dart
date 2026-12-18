import '../../../devices/domain/entities/device.dart';

/// The descriptive fields an administrator may write: exactly those accepted by
/// `POST /devices` and `PATCH /devices/:id` (`docs/backend/ENDPOINTS.md`).
///
/// `isActive` is not one of them — it is its own operation, with consequences —
/// and everything else of a device (`publicId`, presence, diagnostics, dates)
/// is refused by the backend.
enum DeviceField {
  deviceName('Nombre', 100),
  manufacturer('Fabricante', 100),
  model('Modelo', 100),
  androidVersion('Versión de Android', 50),
  appVersion('Versión de la aplicación', 50);

  const DeviceField(this.label, this.maxLength);

  final String label;

  /// Longest value the backend accepts, in characters. The shortest is 1.
  final int maxLength;

  /// What [device] has registered for this field, or `null`.
  String? of(Device device) => switch (this) {
    deviceName => device.name,
    manufacturer => device.manufacturer,
    model => device.model,
    androidVersion => device.androidVersion,
    appVersion => device.appVersion,
  };

  /// Why [text] cannot be sent, or `null` when it can.
  ///
  /// An empty text means "not given", which is fine: every field is optional.
  /// The exception is a field that already has a value ([stored]): the backend
  /// requires at least one character, so it cannot be emptied.
  String? validate(String text, {String? stored}) {
    final value = text.trim();
    if (value.isEmpty) {
      return stored == null || stored.trim().isEmpty
          ? null
          : 'El servidor no permite dejar vacío un dato ya registrado.';
    }
    // Characters, not UTF-16 units: how the backend counts them.
    return value.runes.length > maxLength
        ? 'Máximo $maxLength caracteres.'
        : null;
  }
}

/// The values to send, by field. A field that is absent is not sent.
typedef DeviceFieldValues = Map<DeviceField, String>;

/// What was typed in a form, ready to be sent: trimmed, without blanks.
DeviceFieldValues normalizedDeviceFields(DeviceFieldValues typed) => {
  for (final MapEntry(:key, :value) in typed.entries)
    if (value.trim().isNotEmpty) key: value.trim(),
};

/// Only what [typed] changes of [device]. `PATCH` applies the fields it
/// receives, so sending an untouched one could undo somebody else's edit.
DeviceFieldValues changedDeviceFields(
  Device device,
  DeviceFieldValues typed,
) => {
  for (final MapEntry(:key, :value) in normalizedDeviceFields(typed).entries)
    if (value != key.of(device)) key: value,
};
