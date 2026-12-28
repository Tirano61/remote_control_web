import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/remote_session/presentation/bloc/remote_session/remote_session_bloc.dart';

/// "There is an assistance running" while the technician is somewhere else in
/// the console — the history, or the detail of another device.
///
/// It only reads the session state: the assistance goes on behind, untouched,
/// and this is the way back to it.
class LiveAssistanceNotice extends StatelessWidget {
  const LiveAssistanceNotice({
    required this.onBackToAssistance,
    required this.whileDoing,
    this.noticeKey,
    this.backButtonKey,
    this.exceptDeviceId,
    super.key,
  });

  /// Key of the notice itself, present only while it is shown.
  final Key? noticeKey;

  final Key? backButtonKey;

  final VoidCallback onBackToAssistance;

  /// How the sentence ends: "Sigue abierta [whileDoing]."
  final String whileDoing;

  /// Nothing is shown when the live session is on this device: the screen
  /// already shows that assistance itself.
  final String? exceptDeviceId;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<RemoteSessionBloc, RemoteSessionState>(
      buildWhen: (previous, current) =>
          previous.hasLiveSession != current.hasLiveSession ||
          previous.session?.device?.id != current.session?.device?.id ||
          previous.session?.device?.publicId !=
              current.session?.device?.publicId ||
          previous.session?.device?.name != current.session?.device?.name ||
          previous.session?.device?.alias != current.session?.device?.alias,
      builder: (context, state) {
        final session = state.session;
        if (session == null || !state.hasLiveSession) {
          return const SizedBox.shrink();
        }
        final device = session.device;
        if (exceptDeviceId != null && device?.id == exceptDeviceId) {
          return const SizedBox.shrink();
        }
        final scheme = Theme.of(context).colorScheme;
        final deviceLabel = device == null
            ? ''
            : ' con ${device.name?.trim().isNotEmpty == true ? device.name : device.publicId}'
                  '${device.alias == null ? '' : ' (alias ${device.alias})'}';
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Container(
            key: noticeKey,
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
                        'Sigue abierta $whileDoing.',
                        style: TextStyle(color: scheme.onPrimaryContainer),
                      ),
                    ),
                  ],
                ),
                FilledButton.icon(
                  key: backButtonKey,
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
