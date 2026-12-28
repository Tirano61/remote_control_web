import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/error/failure.dart';
import '../../../../../core/error/result.dart';
import '../../../domain/entities/device_application_inventory.dart';
import '../../../domain/usecases/load_device_applications.dart';

part 'device_applications_state.dart';

/// The application inventory of one device, for as long as it is being shown.
///
/// It asks when it is told to and never by itself: no polling, and nothing on
/// presence or realtime events, because the backend announces no inventory. One
/// request at a time — asking again meanwhile does nothing.
///
/// It belongs to a single device: another one gets another cubit, so a late
/// answer can never be shown under the wrong name.
class DeviceApplicationsCubit extends Cubit<DeviceApplicationsViewState> {
  DeviceApplicationsCubit({
    required this.deviceId,
    required LoadDeviceApplications loadDeviceApplications,
  }) : _loadDeviceApplications = loadDeviceApplications,
       super(const DeviceApplicationsViewState());

  final String deviceId;
  final LoadDeviceApplications _loadDeviceApplications;

  /// The first read, unless there already was one.
  Future<void> loadOnce() async {
    if (state.inventory != null || state.failure != null) return;
    await refresh();
  }

  /// Reads the inventory again. When it fails, the last one received stays.
  Future<void> refresh() async {
    if (isClosed || state.isLoading) return;
    // The failure stays until there is an answer, so its notice does not blink.
    emit(
      DeviceApplicationsViewState(
        inventory: state.inventory,
        failure: state.failure,
        isLoading: true,
      ),
    );
    final result = await _loadDeviceApplications(deviceId);
    if (isClosed) return;
    emit(switch (result) {
      Success(:final value) => DeviceApplicationsViewState(inventory: value),
      Failed(:final failure) => DeviceApplicationsViewState(
        inventory: state.inventory,
        failure: failure,
      ),
    });
  }
}
