import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../features/auth/presentation/widgets/session_dialog.dart';
import '../../../features/devices/presentation/bloc/devices/devices_bloc.dart';
import '../../../features/remote_session_history/domain/time/local_calendar.dart';
import '../../../features/user_administration/presentation/bloc/user_list/user_list_cubit.dart';
import '../../../features/user_administration/presentation/widgets/user_admin_section.dart';
import '../../composition_root.dart';
import '../live_assistance_notice.dart';
import 'device_admin_query.dart';
import 'device_administration_launcher.dart';
import 'user_administration_launcher.dart';
import 'widgets/device_admin_section.dart';

/// What can be administered. Each value is a tab of the administration.
enum AdministrationArea {
  devices('Dispositivos', Icons.tablet_android_outlined),
  users('Usuarios', Icons.group_outlined);

  const AdministrationArea(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// The administration destination of the console, for an `admin` only.
///
/// Like the history, it sits next to the panel: opening it never unmounts the
/// assistance, and the notice leads back to it.
///
/// The accounts live here and nowhere else in the console, so they are gone with
/// this view: when the session ends, and when its user stops being an `admin`.
class ConsoleAdministrationView extends StatefulWidget {
  const ConsoleAdministrationView({
    required this.dependencies,
    required this.ownUserId,
    required this.calendar,
    required this.maxContentWidth,
    required this.launcher,
    required this.onBackToAssistance,
    required this.onOpenDeviceDetail,
    required this.onOpenAddScaleHelp,
    super.key,
  });

  final AppDependencies dependencies;

  /// The administrator using the console.
  final String ownUserId;
  final LocalCalendar calendar;
  final double maxContentWidth;
  final DeviceAdministrationLauncher launcher;
  final VoidCallback onBackToAssistance;
  final ValueChanged<String> onOpenDeviceDetail;

  /// AYUDA of the devices tab: the guide on adding a scale.
  final VoidCallback onOpenAddScaleHelp;

  @override
  State<ConsoleAdministrationView> createState() =>
      ConsoleAdministrationViewState();
}

class ConsoleAdministrationViewState extends State<ConsoleAdministrationView> {
  AdministrationArea _area = AdministrationArea.devices;

  /// What was typed and picked in each tab, and the page of accounts, outlive
  /// the change from one tab to the other.
  final DeviceAdminQueryCubit _deviceQuery = DeviceAdminQueryCubit();
  late final UserListCubit _users = widget.dependencies.createUserListCubit();
  late final UserAdministrationLauncher _userLauncher =
      UserAdministrationLauncher(
        dependencies: widget.dependencies,
        users: _users,
      );

  /// Reads again what is on screen. For the ACTUALIZAR of the console.
  void refresh() {
    switch (_area) {
      case AdministrationArea.devices:
        context.read<DevicesBloc>().add(const DevicesRefreshRequested());
      case AdministrationArea.users:
        _users.refresh();
    }
  }

  void _show(AdministrationArea area) {
    if (area == _area) return;
    setState(() => _area = area);
    // Nobody announces that an account changed, so its list is read each time it
    // is opened.
    if (area == AdministrationArea.users) _users.refresh();
  }

  @override
  void dispose() {
    _deviceQuery.close();
    _users.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BlocListener<UserListCubit, UserListState>(
      bloc: _users,
      listenWhen: (previous, current) => previous.failure != current.failure,
      listener: (context, state) =>
          handleSessionFailure(context, state.failure),
      child: _buildContent(context, theme),
    );
  }

  Widget _buildContent(BuildContext context, ThemeData theme) {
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
                      onSelected: (_) => _show(area),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              switch (_area) {
                AdministrationArea.devices =>
                  BlocProvider<DeviceAdminQueryCubit>.value(
                    value: _deviceQuery,
                    child: DeviceAdminSection(
                      calendar: widget.calendar,
                      launcher: widget.launcher,
                      onOpenDetail: widget.onOpenDeviceDetail,
                      onOpenHelp: widget.onOpenAddScaleHelp,
                    ),
                  ),
                AdministrationArea.users => BlocProvider<UserListCubit>.value(
                  value: _users,
                  child: UserAdminSection(
                    ownUserId: widget.ownUserId,
                    onCreate: () => _userLauncher.createUser(context),
                    onChangeAccess: (user) =>
                        _userLauncher.changeAccess(context, user),
                    onChangePassword: (user) =>
                        _userLauncher.changePassword(context, user),
                    onDelete: (user) => _userLauncher.deleteUser(context, user),
                  ),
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
