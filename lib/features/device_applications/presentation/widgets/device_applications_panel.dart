import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../remote_session_history/domain/time/local_calendar.dart';
import '../bloc/device_applications/device_applications_cubit.dart';
import '../format/device_applications_labels.dart';
import 'device_applications_view.dart';

/// The inventory under a live assistance: folded until it is opened, and in the
/// page, so it never covers the picture nor holds a command back.
///
/// The first opening reads it. Folding and opening it again does not: what was
/// read stays, with its date, and ACTUALIZAR is next to it.
///
/// It needs a [DeviceApplicationsCubit] above it that has not read anything.
class DeviceApplicationsPanel extends StatefulWidget {
  const DeviceApplicationsPanel({
    required this.calendar,
    required this.isOnline,
    super.key,
  });

  final LocalCalendar calendar;
  final bool? isOnline;

  @override
  State<DeviceApplicationsPanel> createState() =>
      _DeviceApplicationsPanelState();
}

class _DeviceApplicationsPanelState extends State<DeviceApplicationsPanel> {
  bool _isOpen = false;

  void _toggle() {
    setState(() => _isOpen = !_isOpen);
    if (_isOpen) context.read<DeviceApplicationsCubit>().loadOnce();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          expanded: _isOpen,
          child: TextButton.icon(
            key: const Key('device_applications_toggle'),
            onPressed: _toggle,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              visualDensity: VisualDensity.compact,
              foregroundColor: theme.colorScheme.onSurfaceVariant,
            ),
            icon: Icon(
              _isOpen ? Icons.expand_less : Icons.expand_more,
              size: 18,
            ),
            label: const Text(kDeviceApplicationsTitle),
          ),
        ),
        if (_isOpen)
          Padding(
            padding: const EdgeInsets.only(left: 26, top: 2),
            child: Column(
              key: const Key('device_applications_panel'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DeviceApplicationsView(
                  calendar: widget.calendar,
                  isOnline: widget.isOnline,
                ),
                const SizedBox(height: 8),
                const DeviceApplicationsRefreshButton(),
              ],
            ),
          ),
      ],
    );
  }
}
