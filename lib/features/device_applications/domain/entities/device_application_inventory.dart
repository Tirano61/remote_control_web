import 'package:equatable/equatable.dart';

/// What the last inventory says about one application of the catalog.
enum DeviceApplicationState {
  /// The tablet looked for it and found it.
  installed,

  /// The tablet looked for it and did not find it.
  notDetected,

  /// No information: that version of Asistencia remota does not check it. It
  /// never means "not installed".
  unknown,
}

/// One application of the backend's catalog, as seen on one device.
class DeviceApplication extends Equatable {
  const DeviceApplication({
    required this.name,
    required this.state,
    this.versionName,
    this.versionCode,
  });

  /// Commercial name. Unique within an inventory.
  final String name;

  final DeviceApplicationState state;

  /// Only for [DeviceApplicationState.installed]; `null` when not known.
  final String? versionName;

  /// The build, as the decimal text the backend sends. Same rules.
  final String? versionCode;

  @override
  List<Object?> get props => [name, state, versionName, versionCode];
}

/// The applications of one device, as its tablet last reported them.
///
/// It is a snapshot taken at [reportedAt], not live data, and it says nothing
/// about the device being connected.
class DeviceApplicationInventory extends Equatable {
  const DeviceApplicationInventory({
    required this.reportedAt,
    this.applications = const [],
  });

  /// The tablet never sent an inventory: nothing is known, which is not the
  /// same as having no applications.
  const DeviceApplicationInventory.neverReported()
    : reportedAt = null,
      applications = const [];

  /// When the backend received this inventory (UTC); `null` only when there
  /// never was one.
  final DateTime? reportedAt;

  /// In the order of the backend: by name.
  final List<DeviceApplication> applications;

  bool get hasReported => reportedAt != null;

  List<DeviceApplication> get installed =>
      _in(DeviceApplicationState.installed);

  List<DeviceApplication> get notDetected =>
      _in(DeviceApplicationState.notDetected);

  List<DeviceApplication> get unknown => _in(DeviceApplicationState.unknown);

  List<DeviceApplication> _in(DeviceApplicationState state) => applications
      .where((application) => application.state == state)
      .toList(growable: false);

  @override
  List<Object?> get props => [reportedAt, applications];
}
