import 'package:flutter/material.dart';

import '../../../../core/presentation/widgets/console_section.dart';
import '../../../../features/device_administration/domain/services/device_enrollment_evidence.dart';
import '../../../../features/devices/domain/entities/device.dart';
import '../device_administration_launcher.dart';

/// The administrative operations on one device, in the order they are offered.
enum DeviceAdminAction {
  edit,
  enrollmentCode,
  setEnabled,
  delete;

  /// It cannot be undone: it is set apart, in the colour of errors.
  bool get isDestructive => this == delete;

  /// A device that is not active cannot be enrolled: the backend refuses it. The
  /// hint saves the trip; the answer is still the backend's.
  bool isAvailableFor(Device device) =>
      this != enrollmentCode || device.isActive;

  String labelFor(Device device) => switch (this) {
    edit => 'EDITAR DATOS',
    enrollmentCode =>
      device.wasSeenActivated ? 'RE-ENROLAR' : 'GENERAR CÓDIGO DE ACTIVACIÓN',
    setEnabled => device.isActive ? 'DESHABILITAR' : 'HABILITAR',
    delete => 'ELIMINAR DISPOSITIVO',
  };

  IconData iconFor(Device device) => switch (this) {
    edit => Icons.edit_outlined,
    enrollmentCode => Icons.vpn_key_outlined,
    setEnabled => device.isActive ? Icons.block : Icons.check_circle_outline,
    delete => Icons.delete_outline,
  };

  /// [onDeleted]: what is left to do where it was asked from once the device is
  /// gone.
  void run(
    BuildContext context,
    DeviceAdministrationLauncher launcher,
    Device device, {
    VoidCallback? onDeleted,
  }) {
    switch (this) {
      case edit:
        launcher.editDevice(context, device);
      case enrollmentCode:
        launcher.issueEnrollmentCode(context, device);
      case setEnabled:
        launcher.setDeviceEnabled(context, device, enabled: !device.isActive);
      case delete:
        launcher.deleteDevice(context, device, onDeleted: onDeleted);
    }
  }
}

const String kEnableToEnrollHint =
    'Habilita el dispositivo para poder generar un código.';

/// The actions of a row of the list, behind one button.
class DeviceAdminMenuButton extends StatelessWidget {
  const DeviceAdminMenuButton({
    required this.device,
    required this.launcher,
    super.key,
  });

  final Device device;
  final DeviceAdministrationLauncher launcher;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final action in DeviceAdminAction.values) ...[
        if (action.isDestructive) const Divider(height: 9),
        MenuItemButton(
          key: Key('admin_${action.name}_${device.id}'),
          style: action.isDestructive ? _destructive(context) : null,
          leadingIcon: Icon(action.iconFor(device), size: 20),
          // The context of the row, not the menu's, which is gone by then.
          onPressed: action.isAvailableFor(device)
              ? () => action.run(context, launcher, device)
              : null,
          child: action.isAvailableFor(device)
              ? Text(action.labelFor(device))
              : Tooltip(
                  message: kEnableToEnrollHint,
                  child: Text(action.labelFor(device)),
                ),
        ),
      ],
    ],
    builder: (context, controller, _) => OutlinedButton.icon(
      key: Key('admin_menu_${device.id}'),
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10),
      ),
      onPressed: () =>
          controller.isOpen ? controller.close() : controller.open(),
      iconAlignment: IconAlignment.end,
      icon: const Icon(Icons.arrow_drop_down, size: 20),
      label: const Text('ACCIONES', softWrap: false),
    ),
  );
}

ButtonStyle _destructive(BuildContext context) {
  final error = Theme.of(context).colorScheme.error;
  return MenuItemButton.styleFrom(foregroundColor: error, iconColor: error);
}

/// The same actions inside the detail of a device, for an administrator.
class DeviceAdministrationSection extends StatelessWidget {
  const DeviceAdministrationSection({
    required this.device,
    required this.launcher,
    this.onDeleted,
    super.key,
  });

  final Device device;
  final DeviceAdministrationLauncher launcher;

  /// The device was deleted: the detail has nothing left to show.
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConsoleSection(
      key: const Key('device_detail_administration'),
      title: 'ADMINISTRACIÓN',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final action in DeviceAdminAction.values)
                OutlinedButton.icon(
                  key: Key('detail_admin_${action.name}'),
                  style: action.isDestructive
                      ? OutlinedButton.styleFrom(
                          foregroundColor: theme.colorScheme.error,
                        )
                      : null,
                  onPressed: action.isAvailableFor(device)
                      ? () => action.run(
                          context,
                          launcher,
                          device,
                          onDeleted: onDeleted,
                        )
                      : null,
                  icon: Icon(action.iconFor(device), size: 18),
                  label: Text(action.labelFor(device)),
                ),
            ],
          ),
          if (!device.isActive)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                kEnableToEnrollHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
