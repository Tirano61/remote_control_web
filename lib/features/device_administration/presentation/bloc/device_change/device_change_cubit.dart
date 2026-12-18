import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/error/failure.dart';
import '../../../../../core/error/operation_outcome.dart';
import '../../../../../core/error/result.dart';
import '../../../../devices/domain/entities/device.dart';
import '../../../domain/entities/device_field.dart';
import '../../../domain/usecases/create_device.dart';
import '../../../domain/usecases/set_device_enabled.dart';
import '../../../domain/usecases/update_device.dart';

part 'device_change_state.dart';

/// One administrative change of a device: create, edit, enable or disable.
///
/// It lives as long as the dialog that asks for it and carries **one** change:
/// a second one is ignored while the first is on its way, and after it was
/// saved. A failed one may be sent again, always by the user.
///
/// It is not a source of truth. The device in [DeviceChangeSaved] is only the
/// answer to this operation; `onDevicesChanged` makes the console read
/// `GET /devices` again, which is where every screen gets its devices from. It
/// is called even when the dialog is already gone — the backend changed all the
/// same — and even after a failure that does not say whether it was applied.
class DeviceChangeCubit extends Cubit<DeviceChangeState> {
  DeviceChangeCubit({
    required CreateDevice createDevice,
    required UpdateDevice updateDevice,
    required SetDeviceEnabled setDeviceEnabled,
    required void Function() onDevicesChanged,
  }) : _createDevice = createDevice,
       _updateDevice = updateDevice,
       _setDeviceEnabled = setDeviceEnabled,
       _onDevicesChanged = onDevicesChanged,
       super(const DeviceChangeIdle());

  final CreateDevice _createDevice;
  final UpdateDevice _updateDevice;
  final SetDeviceEnabled _setDeviceEnabled;
  final void Function() _onDevicesChanged;

  Future<void> create(DeviceFieldValues fields) =>
      _run(() => _createDevice(fields));

  Future<void> edit(Device device, DeviceFieldValues fields) =>
      _run(() => _updateDevice(device, fields));

  Future<void> setEnabled(Device device, {required bool enabled}) =>
      _run(() => _setDeviceEnabled(device, enabled: enabled));

  Future<void> _run(Future<Result<Device>> Function() operation) async {
    if (isClosed || state is DeviceChangeSaving || state is DeviceChangeSaved) {
      return;
    }
    emit(const DeviceChangeSaving());
    final result = await operation();

    switch (result) {
      case Success<Device>(:final value):
        _onDevicesChanged();
        if (!isClosed) emit(DeviceChangeSaved(value));
      case Failed<Device>(:final failure):
        if (failure.callsForReload) _onDevicesChanged();
        if (!isClosed) emit(DeviceChangeFailed(failure));
    }
  }
}
