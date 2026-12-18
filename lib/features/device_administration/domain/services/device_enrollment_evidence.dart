import '../../../devices/domain/entities/device.dart';

/// Whether a device was activated before, as far as `GET /devices` can tell.
extension DeviceEnrollmentEvidence on Device {
  /// Something of this device could only exist after an activation: a
  /// connection, or diagnostics the tablet published with its own credential.
  ///
  /// The backend does not say whether a device has a credential, so `false` is
  /// not "never activated": a tablet that was activated and never connected
  /// looks the same. The wording on screen has to leave room for that.
  bool get wasSeenActivated =>
      isOnline ||
      lastConnectedAt != null ||
      lastDisconnectedAt != null ||
      diagnostics != null;
}
