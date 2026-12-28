import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/error/failure.dart';
import '../../features/auth/domain/entities/authenticated_user.dart';
import '../../features/auth/presentation/bloc/user_session/user_session_bloc.dart';
import '../../features/devices/presentation/bloc/devices/devices_bloc.dart';
import '../../features/help/data/help_catalog.dart';
import '../../features/help/domain/entities/help_guide.dart';
import '../../features/remote_session/presentation/bloc/remote_session/remote_session_bloc.dart';
import '../../features/remote_session/presentation/bloc/remote_transmission/remote_transmission_cubit.dart';
import '../../features/remote_session/presentation/widgets/active_assistance_section.dart';
import '../../features/remote_session/presentation/widgets/start_assistance_button.dart';
import '../../features/remote_session_history/domain/entities/remote_session_history_filters.dart';
import '../../features/remote_session_history/domain/time/local_calendar.dart';
import '../../features/remote_session_history/presentation/bloc/remote_session_history_bloc.dart';
import '../../features/support/domain/entities/support_request_status.dart';
import '../../features/support/presentation/bloc/support_requests/support_requests_bloc.dart';
import '../../features/support/presentation/widgets/support_requests_section.dart';
import '../../features/technician_realtime/presentation/bloc/signaling_join/signaling_join_bloc.dart';
import '../../features/technician_realtime/presentation/bloc/technician_realtime/technician_realtime_bloc.dart';
import '../../features/webrtc/presentation/bloc/webrtc_session/webrtc_session_bloc.dart';
import '../../features/webrtc/presentation/remote_screen/remote_video_renderer.dart';
import '../composition_root.dart';
import 'administration/administration_view.dart';
import 'administration/device_administration_launcher.dart';
import 'administration/widgets/device_admin_actions.dart';
import 'device_applications_launcher.dart';
import 'device_board/device_board_cubit.dart';
import 'device_board/device_board_query.dart';
import 'device_board/widgets/activity_summary_bar.dart';
import 'device_board/widgets/device_board_section.dart';
import 'device_detail/device_detail_cubit.dart';
import 'device_detail/widgets/device_detail_view.dart';
import 'help_view.dart';
import 'history_view.dart';
import 'technician_console_coordinator.dart';

/// Technician console.
///
/// It composes several features without any of them knowing about the others:
/// `auth` owns the session, `support` owns the request queue, `devices` owns
/// the device list, `remote_session` owns the assistance and
/// `technician_realtime` owns the /technicians connection. Every list is
/// loaded independently, so a failure in one never hides the other.
///
/// REST remains the source of truth. Realtime only tells the console that
/// something changed; what changed is always re-read over HTTP.
class DashboardPage extends StatelessWidget {
  const DashboardPage({
    required this.dependencies,
    required this.user,
    super.key,
  });

  final AppDependencies dependencies;
  final AuthenticatedUser user;

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<SupportRequestsBloc>(
          create: (_) => dependencies.createSupportRequestsBloc(),
        ),
        BlocProvider<DevicesBloc>(
          create: (_) => dependencies.createDevicesBloc(),
        ),
        BlocProvider<RemoteSessionBloc>(
          create: (_) => dependencies.createRemoteSessionBloc(),
        ),
        BlocProvider<TechnicianRealtimeBloc>(
          create: (_) => dependencies.createTechnicianRealtimeBloc(),
        ),
        BlocProvider<SignalingJoinBloc>(
          create: (_) => dependencies.createSignalingJoinBloc(),
        ),
        BlocProvider<WebRtcSessionBloc>(
          create: (_) => dependencies.createWebRtcSessionBloc(),
        ),
        // Not lazy: what it says depends on what happened before the
        // assistance view first asks for it (a connection, a lost socket).
        BlocProvider<RemoteTransmissionCubit>(
          lazy: false,
          create: (context) => dependencies.createRemoteTransmissionCubit(
            remoteSessionBloc: context.read<RemoteSessionBloc>(),
            webRtcSessionBloc: context.read<WebRtcSessionBloc>(),
            technicianRealtimeBloc: context.read<TechnicianRealtimeBloc>(),
            devicesBloc: context.read<DevicesBloc>(),
            signalingJoinBloc: context.read<SignalingJoinBloc>(),
          ),
        ),
        // Reads nothing until the history is first opened. It is scoped to
        // this console, so a logout or a revocation throws its rows away with
        // it, and a new login starts from an empty history.
        BlocProvider<RemoteSessionHistoryBloc>(
          create: (context) => dependencies.createRemoteSessionHistoryBloc(
            remoteSessionBloc: context.read<RemoteSessionBloc>(),
            canFilterByTechnician: user.isAdmin,
          ),
        ),
        // Derived from the three BLoCs above; it reads nothing on its own.
        BlocProvider<DeviceBoardCubit>(
          create: (context) => dependencies.createDeviceBoardCubit(
            devicesBloc: context.read<DevicesBloc>(),
            supportRequestsBloc: context.read<SupportRequestsBloc>(),
            remoteSessionBloc: context.read<RemoteSessionBloc>(),
            technicianId: user.id,
          ),
        ),
        // Which device the detail shows; derived from the board only.
        BlocProvider<DeviceDetailCubit>(
          create: (context) => dependencies.createDeviceDetailCubit(
            deviceBoardCubit: context.read<DeviceBoardCubit>(),
          ),
        ),
      ],
      child: _ConsoleCoordinatorScope(
        dependencies: dependencies,
        child: _ConsoleScaffold(
          dependencies: dependencies,
          user: user,
          remoteVideoRendererFactory: dependencies.remoteVideoRendererFactory,
          calendar: dependencies.localCalendar,
          // What makes this an administrator's console. It only decides what is
          // on screen: the backend authorizes each request by itself.
          administration: user.isAdmin
              ? DeviceAdministrationLauncher(dependencies: dependencies)
              : null,
          applications: DeviceApplicationsLauncher(
            createCubit: dependencies.createDeviceApplicationsCubit,
            calendar: dependencies.localCalendar,
          ),
          // One history per opened device, scoped to it from its first read.
          createDeviceHistoryBloc: (context, device) =>
              dependencies.createDeviceHistoryBloc(
                device: device,
                remoteSessionBloc: context.read<RemoteSessionBloc>(),
                canFilterByTechnician: user.isAdmin,
              ),
        ),
      ),
    );
  }
}

/// Keeps the console coordinator alive for as long as the console is on screen.
///
/// Opening the console means the user is authenticated, so this is also where
/// the technician namespace is connected; leaving it — a logout, or a session
/// that was invalidated — disposes the coordinator and closes the socket.
class _ConsoleCoordinatorScope extends StatefulWidget {
  const _ConsoleCoordinatorScope({
    required this.dependencies,
    required this.child,
  });

  final AppDependencies dependencies;
  final Widget child;

  @override
  State<_ConsoleCoordinatorScope> createState() =>
      _ConsoleCoordinatorScopeState();
}

class _ConsoleCoordinatorScopeState extends State<_ConsoleCoordinatorScope> {
  late final TechnicianConsoleCoordinator _coordinator;

  @override
  void initState() {
    super.initState();
    _coordinator = widget.dependencies.createConsoleCoordinator(
      userSessionBloc: context.read<UserSessionBloc>(),
      remoteSessionBloc: context.read<RemoteSessionBloc>(),
      technicianRealtimeBloc: context.read<TechnicianRealtimeBloc>(),
      signalingJoinBloc: context.read<SignalingJoinBloc>(),
      supportRequestsBloc: context.read<SupportRequestsBloc>(),
      devicesBloc: context.read<DevicesBloc>(),
      webRtcSessionBloc: context.read<WebRtcSessionBloc>(),
    )..start();
  }

  @override
  void dispose() {
    unawaited(_coordinator.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The places of the console. They all live on the same page: moving between
/// them never rebuilds the console, never touches the socket and never ends
/// an assistance.
///
/// The detail of a device belongs to the place it was opened from — the panel
/// or the administration — and closes back to it, so it is not a destination of
/// its own: the switch keeps naming that place while it is open.
enum ConsoleDestination {
  panel('Panel', Icons.dashboard_outlined),
  history('Historial', Icons.history),

  /// Only offered to an `admin`.
  administration('Administración', Icons.admin_panel_settings_outlined),

  /// The manual, for every role. Static: it reads nothing.
  help('Ayuda', Icons.help_outline);

  const ConsoleDestination(this.label, this.icon);

  final String label;
  final IconData icon;
}

class _ConsoleScaffold extends StatefulWidget {
  const _ConsoleScaffold({
    required this.dependencies,
    required this.user,
    required this.remoteVideoRendererFactory,
    required this.calendar,
    required this.administration,
    required this.applications,
    required this.createDeviceHistoryBloc,
  });

  final AppDependencies dependencies;
  final AuthenticatedUser user;
  final RemoteVideoRendererFactory remoteVideoRendererFactory;
  final LocalCalendar calendar;

  /// `null` for a user who is not an administrator.
  final DeviceAdministrationLauncher? administration;
  final DeviceApplicationsLauncher applications;
  final DeviceHistoryBlocFactory createDeviceHistoryBloc;

  @override
  State<_ConsoleScaffold> createState() => _ConsoleScaffoldState();
}

/// Lays the console out and moves around it.
///
/// Desktop first: from [twoColumnBreakpoint] the devices and the support
/// queue sit side by side under the activity summary; below it they stack.
/// The open assistance always comes first, full width.
///
/// Panel, history, device detail, administration and help are the children of
/// an [IndexedStack]. The panel — and with it the assistance, its video and its
/// remote control — stays mounted while any of the others is on screen: only its
/// painting, pointer input and focus are suspended. The history, the
/// administration and the help are built the first time they are opened and then
/// kept, so coming back shows the same page, filters and guide. The detail exists
/// while a device is selected, and coming back from it finds the list as it was
/// left.
class _ConsoleScaffoldState extends State<_ConsoleScaffold> {
  /// Content width from which devices and requests share a row.
  static const double twoColumnBreakpoint = 1180;

  /// The console never grows wider than this on a large monitor.
  static const double maxContentWidth = 1440;

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _assistanceKey = GlobalKey(debugLabel: 'assistance');
  final GlobalKey _boardKey = GlobalKey(debugLabel: 'device_board');
  final GlobalKey _supportKey = GlobalKey(debugLabel: 'support_requests');
  final GlobalKey<ConsoleAdministrationViewState> _administrationKey =
      GlobalKey(debugLabel: 'administration');

  ConsoleDestination _destination = ConsoleDestination.panel;

  /// The history has been opened at least once.
  bool _historyBuilt = false;

  /// Same for the administration.
  bool _administrationBuilt = false;

  /// Where the open detail was opened from: it is only on screen there.
  ConsoleDestination _detailHost = ConsoleDestination.panel;

  /// Same as [_historyBuilt], for the help.
  bool _helpBuilt = false;

  /// The guide the help shows, also while it is not on screen.
  HelpGuideId _helpGuide = HelpCatalog.guides.first.id;

  /// Where the help was opened from: its back button returns there.
  ConsoleDestination _helpReturn = ConsoleDestination.panel;

  void _go(ConsoleDestination destination) {
    if (destination == _destination) return;
    final history = context.read<RemoteSessionHistoryBloc>();
    setState(() {
      if (destination == ConsoleDestination.help) {
        _helpReturn = _destination;
        _helpBuilt = true;
      }
      _destination = destination;
      if (destination == ConsoleDestination.history) _historyBuilt = true;
      if (destination == ConsoleDestination.administration) {
        _administrationBuilt = true;
      }
    });
    history.add(
      destination == ConsoleDestination.history
          ? const RemoteSessionHistoryShown()
          : const RemoteSessionHistoryHidden(),
    );
  }

  /// From the history, the administration or a device detail: back to the panel,
  /// with the assistance in view.
  void _backToAssistance() {
    context.read<DeviceDetailCubit>().dismiss();
    _go(ConsoleDestination.panel);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reveal(_assistanceKey);
    });
  }

  /// From a list of devices: the help, on [guide].
  void _openHelp(HelpGuideId guide) {
    setState(() => _helpGuide = guide);
    _go(ConsoleDestination.help);
  }

  /// The back button of the help: the place it was opened from, as it was left.
  void _closeHelp() => _go(_helpReturn);

  String get _helpBackLabel => switch (_helpReturn) {
    ConsoleDestination.history => 'VOLVER AL HISTORIAL',
    ConsoleDestination.administration => 'VOLVER A ADMINISTRACIÓN',
    ConsoleDestination.panel || ConsoleDestination.help => 'VOLVER AL PANEL',
  };

  /// From the board or the administrative list: the detail of one device.
  void _openDeviceDetail(String deviceId) {
    setState(() => _detailHost = _destination);
    context.read<DeviceDetailCubit>().open(deviceId);
  }

  /// From the detail: back to the list it was opened from, as it was left.
  void _closeDeviceDetail() => context.read<DeviceDetailCubit>().dismiss();

  /// From the detail: the general history, filtered by that device. The
  /// detail stays open behind it, so the place it belongs to leads back to it.
  void _openFullHistoryOf(HistoryDeviceFilter device) {
    context.read<RemoteSessionHistoryBloc>().add(
      RemoteSessionHistoryFiltersChanged(
        RemoteSessionHistoryFilters(device: device),
      ),
    );
    _go(ConsoleDestination.history);
  }

  /// The account gained or lost `admin` while the console was open: the backend
  /// said so after refusing an administrative request.
  ///
  /// Whatever only an administrator may see goes at once — the administration is
  /// unmounted with its data, and the history drops its rows and asks again with
  /// the scope it has now. The assistance is not touched: it is this user's own.
  @override
  void didUpdateWidget(covariant _ConsoleScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    final isAdmin = widget.user.isAdmin;
    if (isAdmin == oldWidget.user.isAdmin) return;
    context.read<RemoteSessionHistoryBloc>().add(
      RemoteSessionHistoryScopeChanged(canFilterByTechnician: isAdmin),
    );
    if (isAdmin) return;
    _administrationBuilt = false;
    if (_destination == ConsoleDestination.administration) {
      _destination = ConsoleDestination.panel;
    }
    if (_helpReturn == ConsoleDestination.administration) {
      _helpReturn = ConsoleDestination.panel;
    }
    context.read<DeviceDetailCubit>().dismiss();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// ACTUALIZAR: reads again what is on screen — both panel lists, the history
  /// page, or what is being administered.
  ///
  /// It deliberately does not re-validate the session: `GET /auth/check-status`
  /// is a startup concern, and an expired token is detected by the very requests
  /// this triggers.
  void _refresh() {
    switch (_destination) {
      case ConsoleDestination.panel:
        context.read<SupportRequestsBloc>().add(
          const SupportRequestsRefreshRequested(),
        );
        context.read<DevicesBloc>().add(const DevicesRefreshRequested());
      case ConsoleDestination.history:
        context.read<RemoteSessionHistoryBloc>().add(
          const RemoteSessionHistoryRefreshRequested(),
        );
      case ConsoleDestination.administration:
        _administrationKey.currentState?.refresh();
      // The manual is part of the application: there is nothing to read again,
      // and the button is disabled there.
      case ConsoleDestination.help:
        break;
    }
  }

  /// Scrolls until the block behind [key] is on screen.
  void _reveal(GlobalKey key) {
    final target = key.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  /// Applies a quick filter from the summary and brings the board into view.
  void _showDevices(DeviceBoardFilter filter) {
    context.read<DeviceBoardCubit>().filterSelected(filter);
    _reveal(_boardKey);
  }

  void _showAssistance() {
    if (context.read<RemoteSessionBloc>().state.hasLiveSession) {
      _reveal(_assistanceKey);
    } else {
      _showDevices(DeviceBoardFilter.inAssistance);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final administration = widget.administration;
    return MultiBlocListener(
      listeners: [
        // A rejected User JWT ends the session, wherever it was detected.
        BlocListener<SupportRequestsBloc, SupportRequestsState>(
          listenWhen: _failureChanged,
          listener: (context, state) =>
              _handleFailure(context, state.lastFailure),
        ),
        BlocListener<DevicesBloc, DevicesState>(
          listenWhen: _devicesFailureChanged,
          listener: (context, state) =>
              _handleFailure(context, state.lastFailure),
        ),
        BlocListener<RemoteSessionHistoryBloc, RemoteSessionHistoryState>(
          listenWhen: (previous, current) =>
              previous.lastFailure != current.lastFailure &&
              current.lastFailure != null,
          listener: (context, state) =>
              _handleFailure(context, state.lastFailure),
        ),
        // A refused assignment usually means the device went offline or the
        // request was taken first, so the device list is worth re-reading too.
        BlocListener<SupportRequestsBloc, SupportRequestsState>(
          listenWhen: (previous, current) =>
              _failureChanged(previous, current) &&
              current.lastFailure is ConflictFailure,
          listener: (context, _) =>
              context.read<DevicesBloc>().add(const DevicesRefreshRequested()),
        ),
      ],
      child: Scaffold(
        appBar: _ConsoleAppBar(
          user: user,
          destinations: [
            for (final value in ConsoleDestination.values)
              if (value != ConsoleDestination.administration ||
                  administration != null)
                value,
          ],
          destination: _destination,
          onDestinationSelected: _go,
          onRefresh: _destination == ConsoleDestination.help ? null : _refresh,
        ),
        body: SafeArea(
          child: BlocBuilder<DeviceDetailCubit, DeviceDetailState>(
            buildWhen: (previous, current) => previous.isOpen != current.isOpen,
            builder: (context, detail) {
              final showDetail = detail.isOpen && _destination == _detailHost;
              return IndexedStack(
                index: showDetail
                    ? 2
                    : switch (_destination) {
                        ConsoleDestination.panel => 0,
                        ConsoleDestination.history => 1,
                        ConsoleDestination.administration => 3,
                        ConsoleDestination.help => 4,
                      },
                sizing: StackFit.expand,
                children: [
                  _buildPanel(context),
                  if (_historyBuilt)
                    ConsoleHistoryView(
                      calendar: widget.calendar,
                      maxContentWidth: maxContentWidth,
                      onBackToAssistance: _backToAssistance,
                    )
                  else
                    const SizedBox.shrink(),
                  DeviceDetailView(
                    calendar: widget.calendar,
                    maxContentWidth: maxContentWidth,
                    isVisible: showDetail,
                    createHistoryBloc: widget.createDeviceHistoryBloc,
                    createApplicationsCubit: widget.applications.createCubit,
                    onBack: _closeDeviceDetail,
                    onViewAssistance: _backToAssistance,
                    onOpenFullHistory: _openFullHistoryOf,
                    backLabel: _detailHost == ConsoleDestination.administration
                        ? 'VOLVER A ADMINISTRACIÓN'
                        : 'VOLVER AL PANEL',
                    administration: administration == null
                        ? null
                        : (device) => DeviceAdministrationSection(
                            device: device,
                            launcher: administration,
                            onDeleted: _closeDeviceDetail,
                          ),
                  ),
                  if (administration != null && _administrationBuilt)
                    ConsoleAdministrationView(
                      key: _administrationKey,
                      dependencies: widget.dependencies,
                      ownUserId: user.id,
                      calendar: widget.calendar,
                      maxContentWidth: maxContentWidth,
                      launcher: administration,
                      onBackToAssistance: _backToAssistance,
                      onOpenDeviceDetail: _openDeviceDetail,
                      onOpenAddScaleHelp: () => _openHelp(HelpGuideId.addScale),
                    )
                  else
                    const SizedBox.shrink(),
                  if (_helpBuilt)
                    ConsoleHelpView(
                      isAdministrator: user.isAdmin,
                      guide: _helpGuide,
                      onGuideSelected: (guide) =>
                          setState(() => _helpGuide = guide),
                      maxContentWidth: maxContentWidth,
                      backLabel: _helpBackLabel,
                      onBack: _closeHelp,
                      onBackToAssistance: _backToAssistance,
                    )
                  else
                    const SizedBox.shrink(),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// The panel: assistance, activity summary, devices and requests.
  Widget _buildPanel(BuildContext context) {
    final user = widget.user;
    return SingleChildScrollView(
      key: const Key('console_scroll_view'),
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxContentWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // A live assistance comes first: it is what the technician
              // is doing right now.
              KeyedSubtree(
                key: _assistanceKey,
                child: ActiveAssistanceSection(
                  remoteVideoRendererFactory: widget.remoteVideoRendererFactory,
                  deviceDetailsBuilder: widget.applications.assistancePanel,
                ),
              ),
              BlocBuilder<DeviceBoardCubit, DeviceBoardState>(
                buildWhen: (previous, current) =>
                    previous.summary != current.summary,
                builder: (context, state) => ActivitySummaryBar(
                  key: const Key('activity_summary'),
                  summary: state.summary,
                  onOnlineTap: () => _showDevices(DeviceBoardFilter.online),
                  onOfflineTap: () => _showDevices(DeviceBoardFilter.offline),
                  onPendingTap: () => _reveal(_supportKey),
                  onAssistanceTap: _showAssistance,
                ),
              ),
              const SizedBox(height: 20),
              LayoutBuilder(
                builder: (context, constraints) {
                  final board = KeyedSubtree(
                    key: _boardKey,
                    child: DeviceBoardSection(
                      calendar: widget.calendar,
                      onViewAssistance: () => _reveal(_assistanceKey),
                      onOpenDetail: _openDeviceDetail,
                      onOpenHelp: () => _openHelp(HelpGuideId.addScale),
                    ),
                  );
                  final support = KeyedSubtree(
                    key: _supportKey,
                    child: SupportRequestsSection(
                      technicianId: user.id,
                      now: DateTime.now(),
                      deviceActionBuilder: widget.applications.requestAction,
                      // Only a request this technician owns and the
                      // tablet accepted can start an assistance. The
                      // button hides itself while a session is live,
                      // because the backend allows only one per
                      // technician.
                      ownRequestActionBuilder: (request) =>
                          request.status == SupportRequestStatus.accepted
                          ? StartAssistanceButton(supportRequestId: request.id)
                          : null,
                    ),
                  );

                  if (constraints.maxWidth < twoColumnBreakpoint) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [board, const SizedBox(height: 20), support],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: board),
                      const SizedBox(width: 20),
                      Expanded(flex: 2, child: support),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  static bool _failureChanged(
    SupportRequestsState previous,
    SupportRequestsState current,
  ) =>
      previous.lastFailure != current.lastFailure &&
      current.lastFailure != null;

  static bool _devicesFailureChanged(
    DevicesState previous,
    DevicesState current,
  ) =>
      previous.lastFailure != current.lastFailure &&
      current.lastFailure != null;

  /// Only a `401` invalidates the session.
  ///
  /// A `403`, a conflict or a network problem is reported inside the section
  /// that produced it and the user stays signed in.
  static void _handleFailure(BuildContext context, Failure? failure) {
    if (failure is! AuthFailure) return;
    context.read<UserSessionBloc>().add(const UserSessionInvalidated());
  }
}

/// Console header.
///
/// Collapses to icon-only actions on narrow viewports so the toolbar never
/// overflows; the console is meant for a desktop browser but must survive a
/// small window.
class _ConsoleAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _ConsoleAppBar({
    required this.user,
    required this.destinations,
    required this.destination,
    required this.onDestinationSelected,
    required this.onRefresh,
  });

  /// Below this width the header drops the labels.
  static const double compactBreakpoint = 900;

  /// What a labeled segment of the switch takes besides its text: padding,
  /// icon, the gap between them and its share of the border, at compact
  /// density. The switch makes every segment as wide as the widest one.
  static const double labeledSegmentChrome = 54;

  /// A segment with only its icon.
  static const double iconSegmentWidth = 56;

  /// The monitor icon and the gaps around the product name.
  static const double brandChrome = 24 + 12 + 16;

  static const String productName = 'REMOTE CONTROL';

  final AuthenticatedUser user;

  /// The places this user can go to.
  final List<ConsoleDestination> destinations;
  final ConsoleDestination destination;
  final ValueChanged<ConsoleDestination> onDestinationSelected;

  /// `null` where there is nothing to read again: the button is disabled.
  final VoidCallback? onRefresh;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCompact = MediaQuery.sizeOf(context).width < compactBreakpoint;

    final brandStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
      letterSpacing: 1.5,
    );

    return AppBar(
      titleSpacing: 20,
      // The switch adapts to the width the title really gets, which depends
      // on the actions next to it: labels when there is room, icons when not,
      // and the switch alone when even the product name does not fit. Going
      // somewhere matters more than the brand, so the name gives way first.
      //
      // The widths come from the font the header is drawn with, so the same
      // rule holds for any font, any text size and any number of places.
      title: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final scaler = MediaQuery.textScalerOf(context);
          final widestLabel = destinations
              .map(
                (value) => _textWidth(
                  value.label.toUpperCase(),
                  theme.textTheme.labelLarge,
                  scaler,
                ),
              )
              .fold<double>(0, math.max);
          final labeledWidth =
              destinations.length * (widestLabel + labeledSegmentChrome);
          final iconsWidth = destinations.length * iconSegmentWidth;
          final brandWidth =
              brandChrome + _textWidth(productName, brandStyle, scaler);
          // One pixel of slack for the rounding of the layout.
          final isLabeled = width >= labeledWidth + 1;
          final isBranded =
              width >= (isLabeled ? labeledWidth : iconsWidth) + brandWidth + 1;
          final switcher = _DestinationSwitch(
            destinations: destinations,
            destination: destination,
            isCompact: !isLabeled,
            onSelected: onDestinationSelected,
          );
          if (!isBranded) {
            // Shrunk rather than cut where not even the switch fits.
            return FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: switcher,
            );
          }
          return Row(
            children: [
              Icon(
                Icons.desktop_windows_outlined,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  productName,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: brandStyle,
                ),
              ),
              const SizedBox(width: 16),
              switcher,
            ],
          );
        },
      ),
      actions: [
        _RefreshButton(isCompact: isCompact, onRefresh: onRefresh),
        const SizedBox(width: 8),
        _UserBadge(user: user, isCompact: isCompact),
        const SizedBox(width: 4),
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: isCompact
              ? IconButton(
                  key: const Key('logout_button'),
                  onPressed: () => _signOut(context),
                  icon: const Icon(Icons.logout, size: 20),
                  tooltip: 'Cerrar sesión',
                )
              : TextButton.icon(
                  key: const Key('logout_button'),
                  onPressed: () => _signOut(context),
                  icon: const Icon(Icons.logout, size: 18),
                  label: const Text('SALIR'),
                ),
        ),
      ],
    );
  }

  void _signOut(BuildContext context) =>
      context.read<UserSessionBloc>().add(const UserSessionSignOutRequested());

  /// How wide [text] is drawn in [style].
  static double _textWidth(String text, TextStyle? style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}

/// Panel / Historial, and Administración for an administrator.
class _DestinationSwitch extends StatelessWidget {
  const _DestinationSwitch({
    required this.destinations,
    required this.destination,
    required this.isCompact,
    required this.onSelected,
  });

  final List<ConsoleDestination> destinations;
  final ConsoleDestination destination;
  final bool isCompact;
  final ValueChanged<ConsoleDestination> onSelected;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<ConsoleDestination>(
      key: const Key('console_destination_switch'),
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: [
        for (final value in destinations)
          ButtonSegment(
            value: value,
            icon: Icon(
              value.icon,
              size: 18,
              key: Key('console_nav_${value.name}'),
            ),
            tooltip: isCompact ? value.label : null,
            label: isCompact ? null : Text(value.label.toUpperCase()),
          ),
      ],
      selected: {destination},
      onSelectionChanged: (selection) => onSelected(selection.single),
    );
  }
}

class _RefreshButton extends StatelessWidget {
  const _RefreshButton({required this.isCompact, required this.onRefresh});

  final bool isCompact;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    if (isCompact) {
      return IconButton(
        key: const Key('console_refresh_button'),
        onPressed: onRefresh,
        icon: const Icon(Icons.refresh, size: 20),
        tooltip: 'Actualizar',
      );
    }

    return FilledButton.tonalIcon(
      key: const Key('console_refresh_button'),
      onPressed: onRefresh,
      icon: const Icon(Icons.refresh, size: 18),
      label: const Text('ACTUALIZAR'),
    );
  }
}

class _UserBadge extends StatelessWidget {
  const _UserBadge({required this.user, required this.isCompact});

  final AuthenticatedUser user;
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final avatar = CircleAvatar(
      radius: 14,
      child: Text(
        _initials(user.fullName),
        style: const TextStyle(fontSize: 12),
      ),
    );

    // The email is only a tooltip: it identifies the session without taking
    // toolbar space, and no token or role check depends on it.
    return Tooltip(
      message: '${user.fullName} · ${user.rolesLabel}',
      child: isCompact
          ? avatar
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                avatar,
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(user.fullName, style: theme.textTheme.labelLarge),
                    Text(
                      user.rolesLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  String _initials(String fullName) {
    final parts = fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return (parts[0].substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }
}
