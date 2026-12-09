import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/devices/presentation/bloc/devices/devices_bloc.dart';
import '../../features/remote_session/presentation/bloc/remote_session/remote_session_bloc.dart';
import '../../features/remote_session_history/domain/time/local_calendar.dart';
import '../../features/remote_session_history/presentation/widgets/remote_session_history_section.dart';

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
              _LiveAssistanceNotice(onBackToAssistance: onBackToAssistance),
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

/// "There is an assistance running" while the technician reads the history.
///
/// It only reads the session state: the assistance goes on behind the
/// history, untouched, and this is the way back to it.
class _LiveAssistanceNotice extends StatelessWidget {
  const _LiveAssistanceNotice({required this.onBackToAssistance});

  final VoidCallback onBackToAssistance;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<RemoteSessionBloc, RemoteSessionState>(
      buildWhen: (previous, current) =>
          previous.hasLiveSession != current.hasLiveSession ||
          previous.session?.device?.publicId !=
              current.session?.device?.publicId,
      builder: (context, state) {
        final session = state.session;
        if (session == null || !state.hasLiveSession) {
          return const SizedBox.shrink();
        }
        final scheme = Theme.of(context).colorScheme;
        final device = session.device;
        final deviceLabel = device == null
            ? ''
            : ' con ${device.name?.trim().isNotEmpty == true ? device.name : device.publicId}';
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Container(
            key: const Key('history_live_assistance_notice'),
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.cast_connected,
                      color: scheme.onPrimaryContainer,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'Tienes una asistencia en curso$deviceLabel. '
                        'Sigue abierta mientras consultas el historial.',
                        style: TextStyle(color: scheme.onPrimaryContainer),
                      ),
                    ),
                  ],
                ),
                FilledButton.icon(
                  key: const Key('history_back_to_assistance'),
                  onPressed: onBackToAssistance,
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: const Text('VOLVER A LA ASISTENCIA'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
