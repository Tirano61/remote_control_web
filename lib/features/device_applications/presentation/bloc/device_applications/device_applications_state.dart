part of 'device_applications_cubit.dart';

class DeviceApplicationsViewState extends Equatable {
  const DeviceApplicationsViewState({
    this.inventory,
    this.failure,
    this.isLoading = false,
  });

  /// The last inventory received; `null` until there is one.
  final DeviceApplicationInventory? inventory;

  /// Why the last read failed. With an [inventory], that one is a previous
  /// answer.
  final Failure? failure;

  final bool isLoading;

  @override
  List<Object?> get props => [inventory, failure, isLoading];
}
