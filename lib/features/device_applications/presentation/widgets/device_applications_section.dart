import 'package:flutter/material.dart';

import '../../../../core/presentation/widgets/console_section.dart';
import '../../../remote_session_history/domain/time/local_calendar.dart';
import '../format/device_applications_labels.dart';
import 'device_applications_view.dart';

/// The inventory as a block of the device detail.
class DeviceApplicationsSection extends StatelessWidget {
  const DeviceApplicationsSection({
    required this.calendar,
    required this.isOnline,
    super.key,
  });

  final LocalCalendar calendar;
  final bool? isOnline;

  @override
  Widget build(BuildContext context) => ConsoleSection(
    key: const Key('device_applications_section'),
    title: kDeviceApplicationsTitle.toUpperCase(),
    trailing: const DeviceApplicationsRefreshButton(),
    child: DeviceApplicationsView(calendar: calendar, isOnline: isOnline),
  );
}
