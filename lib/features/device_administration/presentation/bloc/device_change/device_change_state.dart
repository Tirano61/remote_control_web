part of 'device_change_cubit.dart';

/// Where one administrative change stands.
sealed class DeviceChangeState extends Equatable {
  const DeviceChangeState();

  bool get isSaving => this is DeviceChangeSaving;

  @override
  List<Object?> get props => const [];
}

/// Nothing was sent yet.
final class DeviceChangeIdle extends DeviceChangeState {
  const DeviceChangeIdle();
}

/// The request is on its way. Nothing else can be sent meanwhile.
final class DeviceChangeSaving extends DeviceChangeState {
  const DeviceChangeSaving();
}

/// The backend applied it and answered with [device].
final class DeviceChangeSaved extends DeviceChangeState {
  const DeviceChangeSaved(this.device);

  final Device device;

  @override
  List<Object?> get props => [device];
}

final class DeviceChangeFailed extends DeviceChangeState {
  const DeviceChangeFailed(this.failure);

  final Failure failure;

  /// The backend may have applied the change even so.
  bool get isOutcomeUnknown => failure.leavesOutcomeUnknown;

  @override
  List<Object?> get props => [failure];
}
