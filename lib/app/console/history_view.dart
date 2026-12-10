import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/devices/presentation/bloc/devices/devices_bloc.dart';
import '../../features/remote_session_history/domain/time/local_calendar.dart';
import '../../features/remote_session_history/presentation/widgets/remote_session_history_section.dart';
import 'live_assistance_notice.dart';

/// The history destination of the console.
///
/// It composes the history with what the console already knows: the devices
/// of `GET /devices`, so the device filter can resolve a name or a public id,
/// and the technician's live session, so leaving the assistance to look at
/// the history never hides that one is still running.
class ConsoleHistoryView extends StatelessWidget {
  const ConsoleHistoryView({
    required this.calendar,
    required this.maxContentWidth,
    required this.onBackToAssistance,
    super.key,
  });

  final LocalCalendar calendar;
  final double maxContentWidth;
  final VoidCallback onBackToAssistance;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const Key('history_scroll_view'),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxContentWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LiveAssistanceNotice(
                noticeKey: const Key('history_live_assistance_notice'),
                backButtonKey: const Key('history_back_to_assistance'),
                onBackToAssistance: onBackToAssistance,
                whileDoing: 'mientras consultas el historial',
              ),
              BlocBuilder<DevicesBloc, DevicesState>(
                builder: (context, devices) => RemoteSessionHistorySection(
                  devices: devices is DevicesLoaded
                      ? devices.devices
                      : const [],
                  devicesAvailable: devices is DevicesLoaded,
                  calendar: calendar,
                  now: DateTime.now(),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
