import 'package:flutter/material.dart';

import '../../../features/remote_session_history/domain/time/local_calendar.dart';
import '../live_assistance_notice.dart';
import 'device_administration_launcher.dart';
import 'widgets/device_admin_section.dart';

/// What can be administered. Each value is a tab of the administration.
///
/// The users and technicians administration will be another value: the `switch`
/// of [ConsoleAdministrationView] stops compiling until it has its section.
/// Nothing is listed here before it works.
enum AdministrationArea {
  devices('Dispositivos', Icons.tablet_android_outlined);

  const AdministrationArea(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// The administration destination of the console, for an `admin` only.
///
/// Like the history, it sits next to the panel: opening it never unmounts the
/// assistance, and the notice leads back to it.
class ConsoleAdministrationView extends StatefulWidget {
  const ConsoleAdministrationView({
    required this.calendar,
    required this.maxContentWidth,
    required this.launcher,
    required this.onBackToAssistance,
    required this.onOpenDeviceDetail,
    super.key,
  });

  final LocalCalendar calendar;
  final double maxContentWidth;
  final DeviceAdministrationLauncher launcher;
  final VoidCallback onBackToAssistance;
  final ValueChanged<String> onOpenDeviceDetail;

  @override
  State<ConsoleAdministrationView> createState() =>
      _ConsoleAdministrationViewState();
}

class _ConsoleAdministrationViewState extends State<ConsoleAdministrationView> {
  AdministrationArea _area = AdministrationArea.devices;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      key: const Key('administration_scroll_view'),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.maxContentWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LiveAssistanceNotice(
                noticeKey: const Key('administration_live_assistance_notice'),
                backButtonKey: const Key('administration_back_to_assistance'),
                onBackToAssistance: widget.onBackToAssistance,
                whileDoing: 'mientras administras el sistema',
              ),
              Wrap(
                spacing: 20,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'ADMINISTRACIÓN',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                  for (final area in AdministrationArea.values)
                    ChoiceChip(
                      key: Key('administration_area_${area.name}'),
                      avatar: Icon(area.icon, size: 18),
                      showCheckmark: false,
                      label: Text(area.label),
                      selected: area == _area,
                      onSelected: (_) => setState(() => _area = area),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              switch (_area) {
                AdministrationArea.devices => DeviceAdminSection(
                  calendar: widget.calendar,
                  launcher: widget.launcher,
                  onOpenDetail: widget.onOpenDeviceDetail,
                ),
              },
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
