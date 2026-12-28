import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../../core/presentation/widgets/console_section.dart';
import '../../../remote_session_history/domain/time/local_calendar.dart';
import '../../domain/entities/device_application_inventory.dart';
import '../bloc/device_applications/device_applications_cubit.dart';
import '../format/device_applications_labels.dart';

/// The inventory of the [DeviceApplicationsCubit] above it: the same content in
/// the device detail, in the dialog of a request and next to an assistance.
///
/// Installed first; then, each in a group of its own with its explanation, what
/// was looked for and not found, and what nobody looked for.
class DeviceApplicationsView extends StatelessWidget {
  const DeviceApplicationsView({
    required this.calendar,
    required this.isOnline,
    super.key,
  });

  final LocalCalendar calendar;

  /// Current presence of the device; `null` when the console does not know it.
  /// It only qualifies the date of the report.
  final bool? isOnline;

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<DeviceApplicationsCubit, DeviceApplicationsViewState>(
        builder: (context, state) {
          final inventory = state.inventory;
          if (inventory != null) {
            return _Inventory(
              state: state,
              inventory: inventory,
              calendar: calendar,
              isOnline: isOnline,
            );
          }
          final failure = state.failure;
          if (failure != null && !state.isLoading) {
            return Semantics(
              liveRegion: true,
              child: ConsoleErrorState(
                key: const Key('device_applications_error'),
                message:
                    'No se pudieron consultar las aplicaciones. '
                    '${failure.message}',
                onRetry: context.read<DeviceApplicationsCubit>().refresh,
              ),
            );
          }
          return Semantics(
            key: const Key('device_applications_loading'),
            liveRegion: true,
            label: 'Consultando las aplicaciones',
            child: const ConsoleLoadingState(),
          );
        },
      );
}

/// ACTUALIZAR, for whoever shows a [DeviceApplicationsView].
///
/// It stays enabled while it works, so the keyboard does not lose its place; the
/// cubit ignores a second press.
class DeviceApplicationsRefreshButton extends StatelessWidget {
  const DeviceApplicationsRefreshButton({super.key});

  @override
  Widget build(BuildContext context) {
    final isLoading = context.select<DeviceApplicationsCubit, bool>(
      (cubit) => cubit.state.isLoading,
    );
    return TextButton.icon(
      key: const Key('device_applications_refresh'),
      onPressed: context.read<DeviceApplicationsCubit>().refresh,
      icon: isLoading
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.refresh, size: 18),
      label: Text(
        'ACTUALIZAR',
        semanticsLabel: isLoading
            ? 'Actualizando aplicaciones'
            : 'Actualizar aplicaciones',
      ),
    );
  }
}

class _Inventory extends StatelessWidget {
  const _Inventory({
    required this.state,
    required this.inventory,
    required this.calendar,
    required this.isOnline,
  });

  final DeviceApplicationsViewState state;
  final DeviceApplicationInventory inventory;
  final LocalCalendar calendar;
  final bool? isOnline;

  @override
  Widget build(BuildContext context) {
    final failure = state.failure;
    final reportedAt = inventory.reportedAt;
    return Column(
      key: const Key('device_applications'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (failure != null) ...[
          Semantics(
            liveRegion: true,
            child: ConsoleBanner(
              key: const Key('device_applications_refresh_failure'),
              message: refreshFailedMessage(
                calendar,
                inventory,
                failure.message,
              ),
              isError: true,
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (reportedAt == null)
          ..._neverReported(context)
        else
          ..._report(context, reportedAt),
      ],
    );
  }

  List<Widget> _neverReported(BuildContext context) => [
    const _IconLine(
      key: Key('device_applications_never_reported'),
      icon: Icons.hourglass_empty,
      text: kNeverReportedMessage,
      isStrong: true,
    ),
    const SizedBox(height: 4),
    Text(kNeverReportedNote, style: _muted(context)),
    if (isOnline == false) ...[
      const SizedBox(height: 10),
      const _IconLine(
        key: Key('device_applications_offline'),
        icon: Icons.cloud_off_outlined,
        text: kOfflineNeverReportedNote,
      ),
    ],
  ];

  List<Widget> _report(BuildContext context, DateTime reportedAt) {
    final installed = inventory.installed;
    final notDetected = inventory.notDetected;
    final unknown = inventory.unknown;
    return [
      _IconLine(
        key: const Key('device_applications_reported_at'),
        icon: Icons.event_available_outlined,
        text: lastCheckLabel(calendar, reportedAt),
        isStrong: true,
      ),
      const SizedBox(height: 4),
      if (isOnline == false)
        const _IconLine(
          key: Key('device_applications_offline'),
          icon: Icons.cloud_off_outlined,
          text: kOfflineSnapshotNote,
        )
      else
        Text(kSnapshotNote, style: _muted(context)),
      _Group(
        key: const Key('device_applications_installed'),
        icon: Icons.check_circle_outline,
        title: kInstalledTitle,
        count: installed.length,
        note: installed.isEmpty ? noneInstalledMessage(inventory) : null,
        applications: installed,
        showVersion: true,
      ),
      if (notDetected.isNotEmpty)
        _Group(
          key: const Key('device_applications_not_detected'),
          icon: Icons.search_off,
          title: kNotDetectedTitle,
          count: notDetected.length,
          note: kNotDetectedNote,
          applications: notDetected,
        ),
      if (unknown.isNotEmpty)
        _Group(
          key: const Key('device_applications_unknown'),
          icon: Icons.help_outline,
          title: kUnknownTitle,
          count: unknown.length,
          note: kUnknownNote,
          applications: unknown,
        ),
    ];
  }
}

TextStyle? _muted(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.bodySmall?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
  );
}

class _IconLine extends StatelessWidget {
  const _IconLine({
    required this.icon,
    required this.text,
    this.isStrong = false,
    super.key,
  });

  final IconData icon;
  final String text;
  final bool isStrong;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        icon,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          style: isStrong
              ? const TextStyle(fontWeight: FontWeight.w600)
              : Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
  );
}

/// One state, with a heading a screen reader can jump to and, under it, what it
/// means before the names.
class _Group extends StatelessWidget {
  const _Group({
    required this.icon,
    required this.title,
    required this.count,
    required this.note,
    required this.applications,
    this.showVersion = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final int count;
  final String? note;
  final List<DeviceApplication> applications;
  final bool showVersion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 28),
        Row(
          children: [
            Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                container: true,
                header: true,
                child: Text(
                  '$title ($count)',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 2),
                  child: Semantics(
                    container: true,
                    child: Text(note!, style: _muted(context)),
                  ),
                ),
              for (final application in applications)
                Padding(
                  key: ValueKey('device_application_${application.name}'),
                  padding: const EdgeInsets.only(top: 6),
                  // One stop per application: its name and its version together.
                  child: MergeSemantics(
                    child: Wrap(
                      spacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          application.name,
                          style: showVersion
                              ? const TextStyle(fontWeight: FontWeight.w600)
                              : null,
                        ),
                        if (showVersion)
                          Text(
                            applicationVersionLabel(application),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
