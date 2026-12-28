import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failure.dart';
import '../../../../core/presentation/format/elapsed_label.dart';
import '../../../../core/presentation/widgets/console_feedback.dart';
import '../../../../core/presentation/widgets/console_section.dart';
import '../../../../core/presentation/widgets/presence_indicator.dart';
import '../../../../features/auth/presentation/bloc/user_session/user_session_bloc.dart';
import '../../../../features/device_applications/presentation/bloc/device_applications/device_applications_cubit.dart';
import '../../../../features/device_applications/presentation/widgets/device_applications_scope.dart';
import '../../../../features/device_applications/presentation/widgets/device_applications_section.dart';
import '../../../../features/devices/domain/entities/device.dart';
import '../../../../features/devices/presentation/bloc/devices/devices_bloc.dart';
import '../../../../features/devices/presentation/widgets/device_alias_label.dart';
import '../../../../features/remote_session_history/domain/entities/remote_session_history_filters.dart';
import '../../../../features/remote_session_history/domain/time/local_calendar.dart';
import '../../../../features/remote_session_history/presentation/bloc/remote_session_history_bloc.dart';
import '../../../../features/remote_session_history/presentation/format/history_labels.dart';
import '../../../../features/remote_session_history/presentation/widgets/device_history_section.dart';
import '../../../../features/support/domain/entities/support_request.dart';
import '../../device_board/device_board_entry.dart';
import '../../device_board/device_diagnostics_presentation.dart';
import '../../device_board/device_presence_timestamps.dart';
import '../../device_board/widgets/activity_summary_bar.dart';
import '../../device_board/widgets/device_assistance_widgets.dart';
import '../../device_board/widgets/device_diagnostics_widgets.dart';
import '../../live_assistance_notice.dart';
import '../device_detail_cubit.dart';

/// Builds the history BLoC of one device, already scoped to it.
typedef DeviceHistoryBlocFactory =
    RemoteSessionHistoryBloc Function(
      BuildContext context,
      HistoryDeviceFilter device,
    );

/// The detail of one device, inside the console.
///
/// It sits next to the panel and the history in the console's stack: opening
/// it never unmounts the panel, so the assistance, its video and its remote
/// control go on behind it, and "back" finds the board exactly as it was —
/// same scroll, same search, same filter.
///
/// What it shows comes from [DeviceDetailCubit] (presence, assistance, action:
/// the very row of the board) and from a history BLoC created for this device
/// alone. The whole content is keyed by the device id: choosing another
/// device builds a fresh view and a fresh history, so nothing of the previous
/// one can appear, and a late answer for it goes to a closed BLoC.
class DeviceDetailView extends StatelessWidget {
  const DeviceDetailView({
    required this.calendar,
    required this.maxContentWidth,
    required this.isVisible,
    required this.createHistoryBloc,
    required this.createApplicationsCubit,
    required this.onBack,
    required this.onViewAssistance,
    required this.onOpenFullHistory,
    this.backLabel = 'VOLVER AL PANEL',
    this.administration,
    super.key,
  });

  /// Content width from which status and history sit side by side.
  static const double twoColumnBreakpoint = 1100;

  final LocalCalendar calendar;
  final double maxContentWidth;

  /// The detail is the screen being shown (the console is on the panel).
  final bool isVisible;

  final DeviceHistoryBlocFactory createHistoryBloc;

  /// The applications of the device with this internal id. Read once per opened
  /// detail, and again only on request.
  final DeviceApplicationsCubit Function(String deviceId)
  createApplicationsCubit;

  /// Back to the list the detail was opened from, which [backLabel] names.
  final VoidCallback onBack;
  final String backLabel;

  /// The administrative actions on the device, for an administrator; `null` for
  /// everybody else, who then finds no trace of them.
  final Widget Function(Device device)? administration;

  /// VER ASISTENCIA, and VOLVER A LA ASISTENCIA from the notice.
  final VoidCallback onViewAssistance;

  /// VER HISTORIAL COMPLETO, with this device as the filter.
  final ValueChanged<HistoryDeviceFilter> onOpenFullHistory;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DeviceDetailCubit, DeviceDetailState>(
      builder: (context, state) {
        final deviceId = state.deviceId;
        if (deviceId == null) return const SizedBox.shrink();
        final known = state.entry;

        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BackBar(onBack: onBack, label: backLabel),
            const SizedBox(height: 12),
            LiveAssistanceNotice(
              noticeKey: const Key('device_detail_live_assistance_notice'),
              backButtonKey: const Key('device_detail_back_to_assistance'),
              onBackToAssistance: onViewAssistance,
              whileDoing: 'mientras consultas esta ficha',
              exceptDeviceId: deviceId,
            ),
            if (known == null)
              _WithoutDevice(state: state)
            else
              _DeviceContent(
                state: state,
                entry: known,
                calendar: calendar,
                isVisible: isVisible,
                onViewAssistance: onViewAssistance,
                onOpenFullHistory: () =>
                    onOpenFullHistory(_filterOf(known.device)),
                administration: administration,
              ),
            const SizedBox(height: 24),
          ],
        );

        return KeyedSubtree(
          key: ValueKey('device_detail_$deviceId'),
          child: SingleChildScrollView(
            key: const Key('device_detail_scroll_view'),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxContentWidth),
                child: known == null
                    ? content
                    // Above the layout switch, so a resize never recreates the
                    // history nor the applications, nor reads them again. Lazy: built when the history
                    // block first asks for it.
                    : BlocProvider<RemoteSessionHistoryBloc>(
                        create: (context) =>
                            createHistoryBloc(context, _filterOf(known.device)),
                        child: DeviceApplicationsScope(
                          createCubit: () =>
                              createApplicationsCubit(deviceId)..loadOnce(),
                          child: content,
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }

  static HistoryDeviceFilter _filterOf(Device device) => HistoryDeviceFilter(
    id: device.id,
    publicId: device.publicId,
    name: device.name,
  );
}

class _BackBar extends StatelessWidget {
  const _BackBar({required this.onBack, required this.label});

  final VoidCallback onBack;
  final String label;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      key: const Key('device_detail_back'),
      onPressed: onBack,
      icon: const Icon(Icons.arrow_back, size: 18),
      label: Text(label),
    ),
  );
}

/// No row of this device was ever seen: still loading, the list failed, or
/// the id is not (or no longer) in it.
class _WithoutDevice extends StatelessWidget {
  const _WithoutDevice({required this.state});

  final DeviceDetailState state;

  @override
  Widget build(BuildContext context) {
    void reload() =>
        context.read<DevicesBloc>().add(const DevicesRefreshRequested());

    return ConsoleSection(
      key: const Key('device_detail_without_device'),
      title: 'FICHA DEL DISPOSITIVO',
      child: switch (state.status) {
        DeviceDetailStatus.loading ||
        DeviceDetailStatus.closed => const Padding(
          key: Key('device_detail_loading'),
          padding: EdgeInsets.symmetric(vertical: 28),
          child: Center(child: CircularProgressIndicator()),
        ),
        DeviceDetailStatus.unavailable => ConsoleErrorState(
          key: const Key('device_detail_unavailable'),
          message:
              'No se pudo leer la lista de dispositivos. '
              '${state.loadFailure?.message ?? ''}',
          onRetry: reload,
        ),
        DeviceDetailStatus.missing ||
        DeviceDetailStatus.available => const ConsoleEmptyState(
          key: Key('device_detail_not_found'),
          icon: Icons.device_unknown_outlined,
          message: 'El dispositivo no existe o ya no está registrado.',
        ),
      },
    );
  }
}

class _DeviceContent extends StatelessWidget {
  const _DeviceContent({
    required this.state,
    required this.entry,
    required this.calendar,
    required this.isVisible,
    required this.onViewAssistance,
    required this.onOpenFullHistory,
    required this.administration,
  });

  final DeviceDetailState state;
  final DeviceBoardEntry entry;
  final LocalCalendar calendar;
  final bool isVisible;
  final VoidCallback onViewAssistance;
  final VoidCallback onOpenFullHistory;
  final Widget Function(Device device)? administration;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final header = _Header(state: state, entry: entry);
    final statusSection = _StatusSection(
      state: state,
      entry: entry,
      now: now,
      onViewAssistance: onViewAssistance,
    );
    final administrationBuilder = administration;
    // Only on a device the last `GET /devices` listed, like every other action.
    final status = administrationBuilder == null || !state.isCurrent
        ? statusSection
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              statusSection,
              const SizedBox(height: 20),
              administrationBuilder(entry.device),
            ],
          );
    final diagnostics = _DiagnosticsSection(
      device: entry.device,
      calendar: calendar,
      now: now,
      isCurrent: state.isCurrent,
    );
    final applications = DeviceApplicationsSection(
      calendar: calendar,
      isOnline: state.isCurrent ? entry.isOnline : null,
    );
    final data = _DataSection(
      device: entry.device,
      calendar: calendar,
      isCurrent: state.isCurrent,
    );
    // A `401` of this history ends the session, like every other list of the
    // console; a `403`, a `503` or a timeout stay inside the block.
    final history =
        BlocListener<RemoteSessionHistoryBloc, RemoteSessionHistoryState>(
          listenWhen: (previous, current) =>
              previous.lastFailure != current.lastFailure &&
              current.lastFailure is AuthFailure,
          listener: (context, _) => context.read<UserSessionBloc>().add(
            const UserSessionInvalidated(),
          ),
          child: DeviceHistorySection(
            calendar: calendar,
            now: now,
            isVisible: isVisible,
            onOpenFullHistory: onOpenFullHistory,
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < DeviceDetailView.twoColumnBreakpoint) {
              return Column(
                key: const Key('device_detail_stacked'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  status,
                  const SizedBox(height: 20),
                  diagnostics,
                  const SizedBox(height: 20),
                  applications,
                  const SizedBox(height: 20),
                  data,
                  const SizedBox(height: 20),
                  history,
                ],
              );
            }
            return Row(
              key: const Key('device_detail_columns'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      status,
                      const SizedBox(height: 20),
                      diagnostics,
                      const SizedBox(height: 20),
                      applications,
                      const SizedBox(height: 20),
                      data,
                    ],
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(flex: 7, child: history),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Name, public id — big, selectable and copyable — and presence.
class _Header extends StatelessWidget {
  const _Header({required this.state, required this.entry});

  final DeviceDetailState state;
  final DeviceBoardEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final device = entry.device;
    final hasName = device.name?.trim().isNotEmpty == true;
    final hardware = [
      device.manufacturer,
      device.model,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(' ');

    return Card(
      key: const Key('device_detail_header'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        child: Wrap(
          spacing: 24,
          runSpacing: 16,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.tablet_android_outlined,
                    color: scheme.onPrimaryContainer,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        hasName ? device.name!.trim() : 'Sin nombre asignado',
                        key: const Key('device_detail_name'),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontStyle: hasName ? null : FontStyle.italic,
                          color: hasName ? null : scheme.onSurfaceVariant,
                        ),
                      ),
                      if (device.alias case final alias?)
                        DeviceAliasLabel(
                          alias,
                          key: const Key('device_detail_alias'),
                          style: theme.textTheme.titleMedium,
                          maxLines: 3,
                        ),
                      const SizedBox(height: 2),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: SelectableText(
                              device.publicId,
                              key: const Key('device_detail_public_id'),
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.2,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          _CopyButton(
                            key: const Key('device_detail_copy_public_id'),
                            value: device.publicId,
                            tooltip: 'Copiar ID público',
                            copiedMessage: 'ID ${device.publicId} copiado',
                          ),
                        ],
                      ),
                      if (hardware.isNotEmpty)
                        Text(
                          hardware,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (state.isCurrent)
                  PresenceIndicator(
                    key: const Key('device_detail_presence'),
                    isOnline: entry.isOnline,
                  )
                else
                  Text(
                    'Presencia desconocida',
                    key: const Key('device_detail_presence_unknown'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (!device.isActive)
                  Chip(
                    key: const Key('device_detail_disabled'),
                    avatar: Icon(Icons.block, size: 16, color: scheme.error),
                    label: const Text('DESHABILITADO'),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Presence, assistance, related request and the one action available.
class _StatusSection extends StatelessWidget {
  const _StatusSection({
    required this.state,
    required this.entry,
    required this.now,
    required this.onViewAssistance,
  });

  final DeviceDetailState state;
  final DeviceBoardEntry entry;
  final DateTime now;
  final VoidCallback onViewAssistance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final device = entry.device;

    if (!state.isCurrent) {
      // The device left the list: nothing of its row is current any more, and
      // no action is offered on it.
      return ConsoleSection(
        key: const Key('device_detail_status'),
        title: 'ESTADO ACTUAL',
        child: ConsoleBanner(
          key: const Key('device_detail_missing'),
          message: state.status == DeviceDetailStatus.missing
              ? 'Este dispositivo ya no figura en el servidor: pudo haber sido '
                    'eliminado. Se muestran sus últimos datos conocidos y su '
                    'historial.'
              : 'No se pudo leer el estado actual del dispositivo. '
                    '${state.loadFailure?.message ?? ''}',
          isError: true,
        ),
      );
    }

    final assistanceLabel = deviceAssistanceLabel(entry);
    final note = deviceAssistanceNote(entry);
    final request = entry.request;
    final hasAction = DeviceEntryActionButton.hasAction(entry);

    return ConsoleSection(
      key: const Key('device_detail_status'),
      title: 'ESTADO ACTUAL',
      trailing: state.isRefreshing
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.refreshFailure != null) ...[
            ConsoleBanner(
              key: const Key('device_detail_refresh_failure'),
              message:
                  'No se pudo actualizar; se muestran los últimos datos '
                  'recibidos. ${state.refreshFailure!.message}',
              isError: true,
            ),
            const SizedBox(height: 12),
          ],
          _StatusRow(
            label: 'Presencia',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PresenceIndicator(isOnline: entry.isOnline, compact: true),
                const SizedBox(height: 2),
                Text(
                  entry.isOnline
                      ? 'Conectado al servidor. Estar en línea no autoriza el '
                            'control remoto.'
                      : 'Sin conexión con el servidor.',
                  key: const Key('device_detail_presence_note'),
                  style: muted,
                ),
              ],
            ),
          ),
          _StatusRow(
            label: 'Asistencia',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (assistanceLabel != null)
                  DeviceAssistanceBadge(
                    entry: entry,
                    keyPrefix: 'device_detail_assistance_badge_',
                  )
                else
                  Text(
                    state.isAssistanceKnown || entry.hasLiveSession
                        ? 'Sin solicitud de asistencia'
                        : 'Desconocida: no se pudo leer la cola de solicitudes',
                    key: const Key('device_detail_no_request'),
                  ),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      note,
                      key: const Key('device_detail_assistance_note'),
                      style: muted?.copyWith(fontStyle: FontStyle.italic),
                    ),
                  ),
              ],
            ),
          ),
          if (request != null)
            _StatusRow(
              label: 'Solicitud',
              child: _RequestSummary(request: request, now: now),
            ),
          if (!device.isActive)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ConsoleBanner(
                key: const Key('device_detail_disabled_note'),
                message:
                    'Deshabilitado por un administrador: no puede recibir '
                    'asistencia mientras siga así.',
                isError: true,
              ),
            ),
          if (hasAction) ...[
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: DeviceEntryActionButton(
                entry: entry,
                assigningRequestId: state.assigningRequestId,
                onViewAssistance: onViewAssistance,
                keyPrefix: 'detail_',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RequestSummary extends StatelessWidget {
  const _RequestSummary({required this.request, required this.now});

  final SupportRequest request;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final technician = request.technician?.name;
    return Column(
      key: const Key('device_detail_request'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(request.status.description),
        Text(
          'Creada ${elapsedLabel(request.createdAt, now)} · '
          '${shortTimestamp(request.createdAt)}',
          style: muted,
        ),
        if (technician != null && technician.trim().isNotEmpty)
          Text('Técnico: $technician', style: muted),
      ],
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelText = Text(
      label,
      style: theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 380) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [labelText, const SizedBox(height: 4), child],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 110, child: labelText),
              Expanded(child: child),
            ],
          );
        },
      ),
    );
  }
}

/// What the tablet itself last published (BACKEND Prompt 41): installed
/// version, battery, charging state, and when the server received it.
///
/// Read-only and descriptive, from the same `GET /devices` as the rest of the
/// detail: no request of its own, no field to edit — the values can only come
/// from the authenticated Android app. It is kept apart from the presence and
/// the presence dates: a recent report does not mean the tablet is connected,
/// and nothing here enables an action.
class _DiagnosticsSection extends StatelessWidget {
  const _DiagnosticsSection({
    required this.device,
    required this.calendar,
    required this.now,
    required this.isCurrent,
  });

  final Device device;
  final LocalCalendar calendar;

  /// When the detail was built: the age of the report is measured against it.
  final DateTime now;

  /// [device] is the row of the last `GET /devices`; otherwise it is the last
  /// one seen, and nothing is said about the tablet now.
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final diagnostics = device.diagnostics;

    final hint = Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 16, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              kDiagnosticsRefreshHint,
              key: const Key('device_detail_diagnostics_hint'),
              style: muted,
            ),
          ),
        ],
      ),
    );

    if (diagnostics == null) {
      return ConsoleSection(
        key: const Key('device_detail_diagnostics'),
        title: 'DIAGNÓSTICO ANDROID',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.monitor_heart_outlined,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    kNoDiagnosticsMessage,
                    key: const Key('device_detail_diagnostics_none'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(kNoDiagnosticsNote, style: muted),
            hint,
          ],
        ),
      );
    }

    final level = diagnostics.batteryLevel;
    final band = BatteryLevelBand.of(level);
    final isCharging = diagnostics.isCharging;
    final version = diagnostics.appVersion;
    final freshness = DiagnosticsFreshness.of(diagnostics.reportedAt, now);

    return ConsoleSection(
      key: const Key('device_detail_diagnostics'),
      title: 'DIAGNÓSTICO ANDROID',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _DataField(
            fieldKey: 'diag_app_version',
            label: 'Versión instalada',
            value: version == null
                ? kDiagnosticsUnavailable
                : installedVersionLabel(diagnostics)!,
            note: installedVersionNote(device),
            isMissing: version == null,
          ),
          _DataField(
            fieldKey: 'diag_build_number',
            label: 'Número de compilación',
            value: diagnostics.appBuildNumber ?? kDiagnosticsUnavailable,
            isMissing: diagnostics.appBuildNumber == null,
          ),
          _DataField(
            fieldKey: 'diag_battery',
            label: 'Batería',
            value: level == null
                ? kDiagnosticsUnavailable
                : '${batteryLevelLabel(level)} · ${band!.label}',
            leading: level == null
                ? null
                : BatteryLevelIcon(
                    key: const Key('device_detail_battery_icon'),
                    level: level,
                    size: 20,
                  ),
            isMissing: level == null,
          ),
          _DataField(
            fieldKey: 'diag_charging',
            label: 'Estado de carga',
            value: chargingLabel(isCharging),
            note: isCharging == false ? kNotChargingNote : null,
            leading: isCharging == true
                ? Icon(Icons.bolt, size: 18, color: scheme.onSurfaceVariant)
                : null,
            isMissing: isCharging == null,
          ),
          _DataField(
            fieldKey: 'diag_reported_at',
            label: kLastDiagnosticsLabel,
            value: diagnosticsReportedAtLabel(calendar, diagnostics.reportedAt),
            note: diagnosticsReportedAtNote(device, isCurrent: isCurrent),
            isMissing: diagnostics.reportedAt == null,
          ),
          _DataField(
            fieldKey: 'diag_age',
            label: 'Antigüedad',
            value: freshness.label,
            note: freshness.note,
            leading: Icon(
              switch (freshness) {
                DiagnosticsFreshness.recent => Icons.check_circle_outline,
                DiagnosticsFreshness.possiblyOutdated => Icons.schedule,
                DiagnosticsFreshness.old => Icons.warning_amber_rounded,
                DiagnosticsFreshness.aheadOfClock ||
                DiagnosticsFreshness.unknown => Icons.help_outline,
              },
              key: const Key('device_detail_diagnostics_age_icon'),
              size: 18,
              color: switch (freshness) {
                DiagnosticsFreshness.recent => kOnlineColor,
                DiagnosticsFreshness.possiblyOutdated ||
                DiagnosticsFreshness.old => kIntermediateBatteryColor,
                _ => scheme.onSurfaceVariant,
              },
            ),
          ),
          hint,
        ],
      ),
    );
  }
}

/// Everything `GET /devices` says about the device, and nothing it does not.
class _DataSection extends StatelessWidget {
  const _DataSection({
    required this.device,
    required this.calendar,
    required this.isCurrent,
  });

  final Device device;
  final LocalCalendar calendar;

  /// [device] is the row of the last `GET /devices`. Otherwise it is only the
  /// last one seen, and nothing is said about its presence "now".
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    String or(String? value, String missing) =>
        value == null || value.trim().isEmpty ? missing : value.trim();
    final createdAt = device.createdAt;
    final updatedAt = device.updatedAt;
    final record = isCurrent ? DevicePresenceRecord.of(device) : null;

    return ConsoleSection(
      key: const Key('device_detail_data'),
      title: 'DATOS DEL DISPOSITIVO',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _DataField(
            fieldKey: 'name',
            label: 'Nombre',
            value: or(device.name, 'Sin nombre asignado'),
            isMissing: device.name?.trim().isNotEmpty != true,
          ),
          _DataField(
            fieldKey: 'alias',
            label: 'Alias',
            value: device.alias ?? 'Sin alias',
            note:
                'El nombre que usa el cliente. Se cambia desde la tablet o lo '
                'cambia un administrador.',
            isMissing: device.alias == null,
          ),
          _DataField(
            fieldKey: 'public_id',
            label: 'ID público',
            value: device.publicId,
          ),
          _DataField(
            fieldKey: 'manufacturer',
            label: 'Fabricante',
            value: or(device.manufacturer, 'No informado'),
            isMissing: device.manufacturer?.trim().isNotEmpty != true,
          ),
          _DataField(
            fieldKey: 'model',
            label: 'Modelo',
            value: or(device.model, 'No informado'),
            isMissing: device.model?.trim().isNotEmpty != true,
          ),
          _DataField(
            fieldKey: 'android',
            label: 'Versión de Android',
            value: device.androidVersion?.trim().isNotEmpty == true
                ? 'Android ${device.androidVersion!.trim()}'
                : 'No informada',
            isMissing: device.androidVersion?.trim().isNotEmpty != true,
          ),
          // Declared, not verified: what is installed is what the tablet
          // reports in DIAGNÓSTICO ANDROID.
          _DataField(
            fieldKey: 'app_version',
            label: 'Versión registrada',
            value: or(device.appVersion, 'No informada'),
            note:
                'Declarada al activar la tablet o editada por un técnico; la '
                'tablet no la verifica.',
            isMissing: device.appVersion?.trim().isNotEmpty != true,
          ),
          _DataField(
            fieldKey: 'active',
            label: 'Estado administrativo',
            value: device.isActive ? 'Habilitado' : 'Deshabilitado',
          ),
          _DataField(
            fieldKey: 'created_at',
            label: 'Registrado',
            value: createdAt == null
                ? 'No informado'
                : historyDateTimeLabel(calendar, createdAt),
            isMissing: createdAt == null,
          ),
          // Persisted by the backend; independent of the presence shown in
          // ESTADO ACTUAL, which they never override.
          _DataField(
            fieldKey: 'last_connected',
            label: kLastConnectedLabel,
            value: presenceTimestampLabel(calendar, device.lastConnectedAt),
            note: lastConnectedNote(record, device),
            isMissing: device.lastConnectedAt == null,
          ),
          _DataField(
            fieldKey: 'last_disconnected',
            label: kLastDisconnectedLabel,
            value: presenceTimestampLabel(calendar, device.lastDisconnectedAt),
            note: lastDisconnectedNote(record, device),
            isMissing: device.lastDisconnectedAt == null,
          ),
          _DataField(
            fieldKey: 'updated_at',
            label: 'Última modificación del registro',
            value: updatedAt == null
                ? 'No informada'
                : historyDateTimeLabel(calendar, updatedAt),
            note:
                'Cambio de los datos registrados; no indica conexión ni '
                'actividad.',
            isMissing: updatedAt == null,
          ),
          _DataField(
            fieldKey: 'internal_id',
            label: 'Identificador interno',
            value: device.id,
            note: 'UUID para soporte técnico. No es el ID que lee el usuario.',
            copyable: true,
            small: true,
          ),
        ],
      ),
    );
  }
}

class _DataField extends StatelessWidget {
  const _DataField({
    required this.fieldKey,
    required this.label,
    required this.value,
    this.note,
    this.isMissing = false,
    this.copyable = false,
    this.small = false,
    this.leading,
  });

  final String fieldKey;
  final String label;
  final String value;
  final String? note;
  final bool isMissing;
  final bool copyable;
  final bool small;

  /// An icon before the value, repeating it visually — never replacing it.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final valueStyle = (small ? theme.textTheme.bodySmall : null)?.copyWith(
      fontStyle: isMissing ? FontStyle.italic : null,
      color: isMissing ? theme.colorScheme.onSurfaceVariant : null,
    );
    final valueWidget = Row(
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 6)],
        Expanded(
          child: SelectableText(
            value,
            key: Key('device_detail_field_$fieldKey'),
            style:
                valueStyle ??
                TextStyle(
                  fontStyle: isMissing ? FontStyle.italic : null,
                  color: isMissing ? theme.colorScheme.onSurfaceVariant : null,
                ),
          ),
        ),
        if (copyable)
          _CopyButton(
            key: Key('device_detail_copy_$fieldKey'),
            value: value,
            tooltip: 'Copiar',
            copiedMessage: '$label copiado',
          ),
      ],
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        valueWidget,
        if (note != null) Text(note!, style: muted),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final labelText = Text(label, style: muted);
          if (constraints.maxWidth < 420) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [labelText, body],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 170,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: labelText,
                ),
              ),
              Expanded(child: body),
            ],
          );
        },
      ),
    );
  }
}

class _CopyButton extends StatelessWidget {
  const _CopyButton({
    required this.value,
    required this.tooltip,
    required this.copiedMessage,
    super.key,
  });

  final String value;
  final String tooltip;
  final String copiedMessage;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: () async {
      await Clipboard.setData(ClipboardData(text: value));
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(copiedMessage),
            duration: const Duration(seconds: 2),
          ),
        );
    },
    icon: const Icon(Icons.copy, size: 18),
    tooltip: tooltip,
    visualDensity: VisualDensity.compact,
  );
}
