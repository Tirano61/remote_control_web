import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/presentation/deletion/deletion_cubit.dart';
import '../../../features/auth/presentation/widgets/session_dialog.dart';
import '../../../features/device_administration/presentation/bloc/device_change/device_change_cubit.dart';
import '../../../features/device_administration/presentation/bloc/enrollment_code/enrollment_code_cubit.dart';
import '../../../features/device_administration/presentation/widgets/device_access_dialog.dart';
import '../../../features/device_administration/presentation/widgets/device_delete_dialog.dart';
import '../../../features/device_administration/presentation/widgets/device_form_dialog.dart';
import '../../../features/device_administration/presentation/widgets/enrollment_code_dialog.dart';
import '../../../features/devices/domain/entities/device.dart';
import '../../../features/devices/presentation/bloc/devices/devices_bloc.dart';
import '../../../features/remote_session/presentation/bloc/remote_session/remote_session_bloc.dart';
import '../../../features/support/presentation/bloc/support_requests/support_requests_bloc.dart';
import '../../composition_root.dart';
import '../device_board/device_board_cubit.dart';
import '../device_board/device_board_entry.dart';
import 'administration_notice.dart';

/// Opens the administrative dialogs of the console, from the administration and
/// from the detail of a device.
///
/// The console builds one only for an `admin`: without it, no administrative
/// control exists on screen. That is navigation, not security — the backend
/// authorizes every request on its own.
///
/// Each dialog gets a cubit of its own, closed with it. What they have in common
/// is what happens afterwards: the console reads REST again through the BLoCs
/// that already own each list. Nothing is copied from the answer into them.
class DeviceAdministrationLauncher {
  const DeviceAdministrationLauncher({required this.dependencies});

  final AppDependencies dependencies;

  Future<void> createDevice(BuildContext context) async {
    final outcome = await _openForm(context, null);
    if (!context.mounted) return;
    if (outcome case DeviceFormCodeRequested(:final device)) {
      await issueEnrollmentCode(context, device, startNow: true);
    }
  }

  Future<void> editDevice(BuildContext context, Device device) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final outcome = await _openForm(context, device);
    if (outcome == null) return;
    announceAdministration(
      messenger,
      'Cambios guardados en ${outcome.device.displayName}.',
    );
  }

  /// [startNow]: the user already pressed GENERAR CÓDIGO DE ACTIVACIÓN for the
  /// device just created, which has no code nor credential to replace.
  Future<void> issueEnrollmentCode(
    BuildContext context,
    Device device, {
    bool startNow = false,
  }) {
    final devicesBloc = context.read<DevicesBloc>();
    final reload = _reloadOf(context, device.id);
    final hasOwnAssistance = _hasOwnAssistance(context, device.id);
    return showSessionDialog<void>(
      context,
      builder: (_) => MultiBlocProvider(
        providers: [
          BlocProvider<DevicesBloc>.value(value: devicesBloc),
          BlocProvider<EnrollmentCodeCubit>(
            create: (_) {
              final cubit = dependencies.createEnrollmentCodeCubit(
                deviceId: device.id,
                onDevicesChanged: reload,
              );
              if (startNow) cubit.issue();
              return cubit;
            },
          ),
        ],
        child: EnrollmentCodeDialog(
          device: device,
          hasOwnAssistance: hasOwnAssistance,
        ),
      ),
    );
  }

  Future<void> setDeviceEnabled(
    BuildContext context,
    Device device, {
    required bool enabled,
  }) async {
    // Captured now: the row that opened the dialog may be gone by the end, left
    // out by the very filter the change no longer matches.
    final messenger = ScaffoldMessenger.maybeOf(context);
    final reload = _reloadOf(context, device.id);
    final hasOwnAssistance = _hasOwnAssistance(context, device.id);
    final changed = await showSessionDialog<Device>(
      context,
      builder: (_) => BlocProvider<DeviceChangeCubit>(
        create: (_) =>
            dependencies.createDeviceChangeCubit(onDevicesChanged: reload),
        child: DeviceAccessDialog(
          device: device,
          enable: enabled,
          hasOwnAssistance: hasOwnAssistance,
        ),
      ),
    );
    if (changed == null) return;
    announceAdministration(
      messenger,
      '${changed.displayName} quedó '
      '${changed.isActive ? 'habilitado' : 'deshabilitado'}.',
    );
  }

  /// Deletes [device] for good, after its dialog.
  ///
  /// What the console knows of its assistance comes from the board, as it
  /// changes: the user's own live assistance keeps the deletion from being
  /// sent, because the backend would refuse it. [onDeleted] is told once it is
  /// done.
  Future<void> deleteDevice(
    BuildContext context,
    Device device, {
    VoidCallback? onDeleted,
  }) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final reload = _reloadAfterDeletionOf(context);
    final board = context.read<DeviceBoardCubit>();
    final proof = await showSessionDialog<DeletionProof>(
      context,
      builder: (_) => MultiBlocProvider(
        providers: [
          BlocProvider<DeviceBoardCubit>.value(value: board),
          BlocProvider<DeletionCubit>(
            create: (_) => dependencies.createDeviceDeletionCubit(
              device: device,
              onDevicesChanged: reload,
            ),
          ),
        ],
        child:
            BlocSelector<DeviceBoardCubit, DeviceBoardState, DeviceAssistance>(
              selector: (state) => _assistanceOf(state, device.id),
              builder: (_, assistance) => DeviceDeleteDialog(
                device: device,
                hasOwnAssistance: assistance.hasLiveSession,
                hasRequestOfAnotherTechnician:
                    assistance == DeviceAssistance.withOtherTechnician,
              ),
            ),
      ),
    );
    if (proof == null) return;
    onDeleted?.call();
    final name = '${device.displayName} (${device.publicId})';
    announceAdministration(
      messenger,
      proof == DeletionProof.notListed
          ? 'No llegó la respuesta del servidor, pero $name ya no figura en el '
                'listado: quedó eliminado.'
          : 'Se eliminó $name.',
    );
  }

  static DeviceAssistance _assistanceOf(DeviceBoardState board, String id) {
    for (final entry in board.entries) {
      if (entry.id == id) return entry.assistance;
    }
    return DeviceAssistance.none;
  }

  /// Reads `GET /devices` again, and the support requests: the deletion
  /// cancelled the open ones of the device, and only some consoles are told.
  ///
  /// The BLoCs are captured when the dialog opens. After a sign out they are
  /// closed and nothing is asked for.
  static void Function() _reloadAfterDeletionOf(BuildContext context) {
    final devices = context.read<DevicesBloc>();
    final support = context.read<SupportRequestsBloc>();
    return () {
      if (!devices.isClosed) devices.add(const DevicesRefreshRequested());
      if (!support.isClosed) {
        support.add(const SupportRequestsRefreshRequested());
      }
    };
  }

  Future<DeviceFormOutcome?> _openForm(BuildContext context, Device? device) {
    final devicesBloc = context.read<DevicesBloc>();
    final reload = _reloadOf(context, device?.id, isTextOnly: true);
    return showSessionDialog<DeviceFormOutcome>(
      context,
      builder: (_) => BlocProvider<DeviceChangeCubit>(
        create: (_) =>
            dependencies.createDeviceChangeCubit(onDevicesChanged: reload),
        child: DeviceFormDialog(
          device: device,
          changes: device == null
              ? null
              : devicesBloc.stream.expand(
                  (state) => state is DevicesLoaded
                      ? state.devices.where((listed) => listed.id == device.id)
                      : const <Device>[],
                ),
        ),
      ),
    );
  }

  /// Reads `GET /devices` again and, when the change may have ended the user's
  /// own assistance on that device, the two lists it belongs to.
  ///
  /// Normally `remote-session:closed` and `device:presence-updated` got there
  /// first and there is nothing live left to check; with the socket down, this
  /// is how the console finds out. A session that ended never comes back from
  /// these reads: `RemoteSessionBloc` guarantees it.
  ///
  /// [isTextOnly]: the change cannot end an assistance — an edit of the name or
  /// the alias — so the session is read only to paint them, and a network that
  /// fails on that read does not suspend remote control.
  ///
  /// The BLoCs are captured when the dialog opens. After a sign out they are
  /// closed and nothing is asked for.
  static void Function() _reloadOf(
    BuildContext context,
    String? deviceId, {
    bool isTextOnly = false,
  }) {
    final devices = context.read<DevicesBloc>();
    final support = context.read<SupportRequestsBloc>();
    final session = context.read<RemoteSessionBloc>();
    return () {
      if (!devices.isClosed) devices.add(const DevicesRefreshRequested());
      if (deviceId == null || session.isClosed || support.isClosed) return;
      if (_isLiveOn(session.state, deviceId)) {
        session.add(
          isTextOnly
              ? RemoteSessionDeviceRefreshRequested(deviceId)
              : const RemoteSessionRefreshRequested(),
        );
        support.add(const SupportRequestsRefreshRequested());
      }
    };
  }

  static bool _hasOwnAssistance(BuildContext context, String deviceId) =>
      _isLiveOn(context.read<RemoteSessionBloc>().state, deviceId);

  static bool _isLiveOn(RemoteSessionState state, String deviceId) =>
      state.hasLiveSession && state.session?.device?.id == deviceId;
}
