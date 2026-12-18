import 'package:flutter/material.dart';

import '../../../../core/presentation/widgets/presence_indicator.dart';
import '../../../../features/devices/domain/entities/device.dart';
import '../../../../features/remote_session_history/domain/time/local_calendar.dart';
import '../../device_board/device_diagnostics_presentation.dart';
import '../../device_board/device_presence_timestamps.dart';
import '../device_administration_launcher.dart';
import 'device_admin_actions.dart';

/// The devices of the administrative list, in the backend's order.
///
/// A table from [tableBreakpoint]; below it, one card per device with the same
/// data, so nothing is cut on a narrow window.
class DeviceAdminResults extends StatelessWidget {
  const DeviceAdminResults({
    required this.devices,
    required this.calendar,
    required this.launcher,
    required this.onOpenDetail,
    super.key,
  });

  static const double tableBreakpoint = 1080;

  final List<Device> devices;
  final LocalCalendar calendar;
  final DeviceAdministrationLauncher launcher;
  final ValueChanged<String> onOpenDetail;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final isTable = constraints.maxWidth >= tableBreakpoint;
      return Column(
        key: Key(isTable ? 'device_admin_table' : 'device_admin_cards'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isTable) ...[const _TableHeader(), const Divider(height: 1)],
          for (final device in devices)
            if (isTable) ...[
              _TableRow(
                key: ValueKey('device_admin_row_${device.id}'),
                device: device,
                calendar: calendar,
                actions: _actionsOf(device),
              ),
              const Divider(height: 1),
            ] else
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _DeviceCard(
                  key: ValueKey('device_admin_row_${device.id}'),
                  device: device,
                  calendar: calendar,
                  actions: _actionsOf(device),
                ),
              ),
        ],
      );
    },
  );

  List<Widget> _actionsOf(Device device) => [
    TextButton(
      key: Key('admin_open_detail_${device.id}'),
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      onPressed: () => onOpenDetail(device.id),
      child: const Text('VER FICHA', softWrap: false),
    ),
    DeviceAdminMenuButton(device: device, launcher: launcher),
  ];
}

const String _notInformed = 'No informado';

String _orNotInformed(String? value) =>
    value == null || value.trim().isEmpty ? _notInformed : value.trim();

String _reportedVersion(Device device) =>
    installedVersionLabel(device.diagnostics) ?? kDiagnosticsUnavailable;

/// Column widths of the table, as flex factors.
class _Columns {
  static const int device = 19;
  static const int manufacturer = 11;
  static const int model = 12;
  static const int status = 15;
  static const int presence = 9;
  static const int connected = 13;
  static const int disconnected = 13;
  static const int version = 11;
  static const int actions = 22;
}

Widget _cell(int flex, Widget child) => Expanded(
  flex: flex,
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: child,
  ),
);

class _TableHeader extends StatelessWidget {
  const _TableHeader();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.4,
    );
    Widget cell(int flex, String text) =>
        _cell(flex, Text(text, style: style, maxLines: 3));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          cell(_Columns.device, 'DISPOSITIVO'),
          cell(_Columns.manufacturer, 'FABRICANTE'),
          cell(_Columns.model, 'MODELO'),
          cell(_Columns.status, 'ESTADO'),
          cell(_Columns.presence, 'PRESENCIA'),
          cell(_Columns.connected, 'ÚLTIMA CONEXIÓN'),
          cell(_Columns.disconnected, 'ÚLTIMA DESCONEXIÓN DETECTADA'),
          cell(_Columns.version, 'VERSIÓN INFORMADA POR ANDROID'),
          cell(_Columns.actions, ''),
        ],
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({
    required this.device,
    required this.calendar,
    required this.actions,
    super.key,
  });

  final Device device;
  final LocalCalendar calendar;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    Widget text(String value) => Tooltip(
      message: value,
      child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          _cell(_Columns.device, _Identity(device: device)),
          _cell(
            _Columns.manufacturer,
            text(_orNotInformed(device.manufacturer)),
          ),
          _cell(_Columns.model, text(_orNotInformed(device.model))),
          _cell(
            _Columns.status,
            Align(
              alignment: Alignment.centerLeft,
              child: DeviceAccessChip(isActive: device.isActive),
            ),
          ),
          _cell(
            _Columns.presence,
            Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: PresenceIndicator(
                  isOnline: device.isOnline,
                  compact: true,
                ),
              ),
            ),
          ),
          _cell(
            _Columns.connected,
            text(presenceTimestampLabel(calendar, device.lastConnectedAt)),
          ),
          _cell(
            _Columns.disconnected,
            text(presenceTimestampLabel(calendar, device.lastDisconnectedAt)),
          ),
          _cell(_Columns.version, text(_reportedVersion(device))),
          _cell(
            _Columns.actions,
            Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: actions),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.device,
    required this.calendar,
    required this.actions,
    super.key,
  });

  final Device device;
  final LocalCalendar calendar;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$label: ', style: muted),
            TextSpan(text: value),
          ],
        ),
      ),
    );
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Identity(device: device),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                DeviceAccessChip(isActive: device.isActive),
                PresenceIndicator(isOnline: device.isOnline, compact: true),
              ],
            ),
            const SizedBox(height: 10),
            line('Fabricante', _orNotInformed(device.manufacturer)),
            line('Modelo', _orNotInformed(device.model)),
            line(
              kLastConnectedLabel,
              presenceTimestampLabel(calendar, device.lastConnectedAt),
            ),
            line(
              kLastDisconnectedLabel,
              presenceTimestampLabel(calendar, device.lastDisconnectedAt),
            ),
            line('Versión informada por Android', _reportedVersion(device)),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: actions,
            ),
          ],
        ),
      ),
    );
  }
}

/// Name — or that it has none — over the public id.
class _Identity extends StatelessWidget {
  const _Identity({required this.device});

  final Device device;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasName = device.name?.trim().isNotEmpty == true;
    final name = hasName ? device.name!.trim() : 'Sin nombre asignado';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Tooltip(
          message: name,
          child: Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
              fontStyle: hasName ? null : FontStyle.italic,
              color: hasName ? null : scheme.onSurfaceVariant,
            ),
          ),
        ),
        Text(
          device.publicId,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// The administrative state: icon and word, never the colour alone, and nothing
/// that looks like presence.
class DeviceAccessChip extends StatelessWidget {
  const DeviceAccessChip({required this.isActive, super.key});

  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = isActive
        ? (scheme.secondaryContainer, scheme.onSecondaryContainer)
        : (scheme.errorContainer, scheme.onErrorContainer);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isActive ? Icons.verified_user_outlined : Icons.block,
            size: 14,
            color: foreground,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              isActive ? 'HABILITADO' : 'DESHABILITADO',
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: TextStyle(
                color: foreground,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
