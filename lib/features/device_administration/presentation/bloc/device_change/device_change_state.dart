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
  const DeviceChangeFailed(
    this.failure, {
    this.reading = const DeviceReadingNotAsked(),
  });

  final Failure failure;

  /// What the backend holds now, asked for when an edit was left unknown.
  final DeviceReading reading;

  /// The backend may have applied the change even so.
  bool get isOutcomeUnknown => failure.leavesOutcomeUnknown;

  @override
  List<Object?> get props => [failure, reading];
}

/// The read of a device after an edit whose answer never arrived.
///
/// It says what the backend held **when it was asked**, and no more: the edit
/// itself may still be on its way and be applied later.
sealed class DeviceReading extends Equatable {
  const DeviceReading();

  @override
  List<Object?> get props => const [];
}

final class DeviceReadingNotAsked extends DeviceReading {
  const DeviceReadingNotAsked();
}

final class DeviceReadingInProgress extends DeviceReading {
  const DeviceReadingInProgress();
}

final class DeviceReadingDone extends DeviceReading {
  const DeviceReadingDone(this.device);

  final Device device;

  @override
  List<Object?> get props => [device];
}

/// `GET /devices` does not list it: it was deleted.
final class DeviceReadingNotListed extends DeviceReading {
  const DeviceReadingNotListed();
}

final class DeviceReadingFailed extends DeviceReading {
  const DeviceReadingFailed(this.failure);

  final Failure failure;

  @override
  List<Object?> get props => [failure];
}
