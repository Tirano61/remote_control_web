import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/auth/presentation/widgets/session_dialog.dart';
import '../../features/device_applications/presentation/bloc/device_applications/device_applications_cubit.dart';
import '../../features/device_applications/presentation/widgets/device_applications_dialog.dart';
import '../../features/device_applications/presentation/widgets/device_applications_panel.dart';
import '../../features/device_applications/presentation/widgets/device_applications_scope.dart';
import '../../features/devices/presentation/bloc/devices/devices_bloc.dart';
import '../../features/remote_session/domain/entities/remote_session_device.dart';
import '../../features/remote_session/presentation/presence/session_device_presence.dart';
import '../../features/remote_session_history/domain/time/local_calendar.dart';
import '../../features/support/domain/entities/support_request.dart';

/// Brings the application inventory to the places of the console where a device
/// is being attended, without those features knowing about it.
class DeviceApplicationsLauncher {
  const DeviceApplicationsLauncher({
    required this.createCubit,
    required this.calendar,
  });

  /// The inventory of the device with this internal id, not read yet.
  final DeviceApplicationsCubit Function(String deviceId) createCubit;
  final LocalCalendar calendar;

  /// VER APLICACIONES, on the card of [request].
  Widget requestAction(BuildContext context, SupportRequest request) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: TextButton.icon(
      key: ValueKey('request_applications_${request.id}'),
      onPressed: () => showForRequest(context, request),
      icon: const Icon(Icons.apps, size: 18),
      label: Text(
        'VER APLICACIONES',
        semanticsLabel: 'Ver aplicaciones de ${request.deviceLabel}',
      ),
    ),
  );

  Future<void> showForRequest(BuildContext context, SupportRequest request) {
    final devicesBloc = context.read<DevicesBloc>();
    return showSessionDialog<void>(
      context,
      barrierDismissible: true,
      builder: (_) => BlocProvider<DevicesBloc>.value(
        value: devicesBloc,
        child: DeviceApplicationsScope(
          createCubit: () => createCubit(request.deviceId)..loadOnce(),
          child: BlocSelector<DevicesBloc, DevicesState, bool?>(
            selector: (devices) => _isOnline(request, devices),
            builder: (context, isOnline) => DeviceApplicationsDialog(
              deviceLabel: request.deviceLabel,
              publicId: request.device?.publicId,
              alias: request.device?.alias,
              calendar: calendar,
              isOnline: isOnline,
            ),
          ),
        ),
      ),
    );
  }

  /// The folded panel under the live assistance on [device].
  Widget assistancePanel(RemoteSessionDevice device) => DeviceApplicationsScope(
    createCubit: () => createCubit(device.id),
    child: BlocSelector<DevicesBloc, DevicesState, bool>(
      selector: (devices) => isSessionDeviceOnline(device, devices),
      builder: (context, isOnline) =>
          DeviceApplicationsPanel(calendar: calendar, isOnline: isOnline),
    ),
  );

  /// The device list is the freshest answer about presence; the request's own
  /// copy stands in for a device that is not in it.
  static bool? _isOnline(SupportRequest request, DevicesState devices) {
    if (devices is DevicesLoaded) {
      for (final device in devices.devices) {
        if (device.id == request.deviceId) return device.isOnline;
      }
    }
    return request.device?.isOnline;
  }
}
