import 'package:flutter/material.dart';

import '../../../../core/presentation/widgets/console_dialog_parts.dart';
import '../../../devices/presentation/widgets/device_alias_label.dart';
import '../../../remote_session_history/domain/time/local_calendar.dart';
import '../format/device_applications_labels.dart';
import 'device_applications_view.dart';

/// The inventory of one device over the console, for whoever is looking at its
/// request. Read only: closing it loses nothing.
class DeviceApplicationsDialog extends StatelessWidget {
  const DeviceApplicationsDialog({
    required this.deviceLabel,
    required this.publicId,
    required this.calendar,
    required this.isOnline,
    this.alias,
    super.key,
  });

  final String deviceLabel;

  /// `null` when the request does not carry it.
  final String? publicId;
  final String? alias;
  final LocalCalendar calendar;
  final bool? isOnline;

  @override
  Widget build(BuildContext context) {
    final id = publicId;
    return ConsoleDialogFrame(
      key: const Key('device_applications_dialog'),
      title: kDeviceApplicationsTitle,
      actions: [
        const DeviceApplicationsRefreshButton(),
        FilledButton(
          key: const Key('device_applications_close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('CERRAR'),
        ),
      ],
      children: [
        Text(
          id == null || id == deviceLabel ? deviceLabel : '$deviceLabel · $id',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (alias case final alias?) DeviceAliasLabel(alias),
        const SizedBox(height: 16),
        DeviceApplicationsView(calendar: calendar, isOnline: isOnline),
      ],
    );
  }
}
