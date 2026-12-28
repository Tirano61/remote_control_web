import '../core/auth/user_token_provider.dart';
import '../core/config/app_config.dart';
import '../core/network/api_client.dart';
import '../core/network/dio_api_client.dart';
import '../core/network/rejected_token_reporter.dart';
import '../core/presentation/deletion/deletion_cubit.dart';
import '../features/auth/data/datasources/auth_remote_data_source.dart';
import '../features/auth/data/repositories/auth_repository_impl.dart';
import '../features/auth/data/storage/browser_user_token_storage.dart';
import '../features/auth/domain/repositories/auth_repository.dart';
import '../features/auth/domain/usecases/log_in.dart';
import '../features/auth/domain/usecases/log_out.dart';
import '../features/auth/domain/usecases/restore_session.dart';
import '../features/auth/domain/usecases/verify_session.dart';
import '../features/auth/presentation/bloc/login/login_cubit.dart';
import '../features/auth/presentation/bloc/user_session/user_session_bloc.dart';
import '../features/device_administration/data/datasources/device_administration_remote_data_source.dart';
import '../features/device_administration/data/repositories/device_administration_repository_impl.dart';
import '../features/device_administration/domain/repositories/device_administration_repository.dart';
import '../features/device_administration/domain/usecases/create_device.dart';
import '../features/device_administration/domain/usecases/delete_device.dart';
import '../features/device_administration/domain/usecases/is_device_listed.dart';
import '../features/device_administration/domain/usecases/issue_enrollment_code.dart';
import '../features/device_administration/domain/usecases/set_device_enabled.dart';
import '../features/device_administration/domain/usecases/update_device.dart';
import '../features/device_administration/presentation/bloc/device_change/device_change_cubit.dart';
import '../features/device_administration/presentation/bloc/enrollment_code/enrollment_code_cubit.dart';
import '../features/device_applications/data/datasources/device_applications_remote_data_source.dart';
import '../features/device_applications/data/repositories/device_applications_repository_impl.dart';
import '../features/device_applications/domain/repositories/device_applications_repository.dart';
import '../features/device_applications/domain/usecases/load_device_applications.dart';
import '../features/device_applications/presentation/bloc/device_applications/device_applications_cubit.dart';
import '../features/devices/data/datasources/devices_remote_data_source.dart';
import '../features/devices/data/repositories/device_repository_impl.dart';
import '../features/devices/domain/entities/device.dart';
import '../features/devices/domain/repositories/device_repository.dart';
import '../features/devices/domain/usecases/load_devices.dart';
import '../features/devices/presentation/bloc/devices/devices_bloc.dart';
import '../features/remote_session/data/datasources/remote_sessions_remote_data_source.dart';
import '../features/remote_session/data/repositories/remote_session_repository_impl.dart';
import '../features/remote_session/data/storage/browser_pending_remote_session_close_store.dart';
import '../features/remote_session/domain/repositories/remote_session_repository.dart';
import '../features/remote_session/domain/storage/pending_remote_session_close_store.dart';
import '../features/remote_session/domain/usecases/activate_remote_session.dart';
import '../features/remote_session/domain/usecases/close_remote_session.dart';
import '../features/remote_session/domain/usecases/create_remote_session.dart';
import '../features/remote_session/domain/usecases/load_current_remote_session.dart';
import '../features/remote_session/domain/usecases/load_remote_session.dart';
import '../features/remote_session/presentation/bloc/remote_session/remote_session_bloc.dart';
import '../features/remote_session/presentation/bloc/remote_transmission/remote_transmission_cubit.dart';
import '../features/remote_session_history/data/datasources/remote_session_history_remote_data_source.dart';
import '../features/remote_session_history/data/repositories/remote_session_history_repository_impl.dart';
import '../features/remote_session_history/domain/entities/remote_session_history_filters.dart';
import '../features/remote_session_history/domain/repositories/remote_session_history_repository.dart';
import '../features/remote_session_history/domain/time/local_calendar.dart';
import '../features/remote_session_history/domain/usecases/load_remote_session_history.dart';
import '../features/remote_session_history/presentation/bloc/remote_session_history_bloc.dart';
import '../features/remote_session_history/presentation/invalidation/own_session_changes.dart';
import '../features/signaling/data/technician_signaling_client_impl.dart';
import '../features/signaling/domain/client/technician_signaling_client.dart';
import '../features/support/data/datasources/support_remote_data_source.dart';
import '../features/support/data/repositories/support_request_repository_impl.dart';
import '../features/support/domain/repositories/support_request_repository.dart';
import '../features/support/domain/usecases/assign_support_request.dart';
import '../features/support/domain/usecases/load_support_requests.dart';
import '../features/support/presentation/bloc/support_requests/support_requests_bloc.dart';
import '../features/technician_realtime/data/technician_realtime_client_impl.dart';
import '../features/technician_realtime/domain/client/technician_realtime_client.dart';
import '../features/technician_realtime/presentation/bloc/signaling_join/signaling_join_bloc.dart';
import '../features/technician_realtime/presentation/bloc/technician_realtime/technician_realtime_bloc.dart';
import '../features/user_administration/data/datasources/user_administration_remote_data_source.dart';
import '../features/user_administration/data/repositories/user_administration_repository_impl.dart';
import '../features/user_administration/domain/entities/administered_user.dart';
import '../features/user_administration/domain/repositories/user_administration_repository.dart';
import '../features/user_administration/domain/usecases/change_user_password.dart';
import '../features/user_administration/domain/usecases/create_user.dart';
import '../features/user_administration/domain/usecases/delete_user.dart';
import '../features/user_administration/domain/usecases/is_user_listed.dart';
import '../features/user_administration/domain/usecases/load_users.dart';
import '../features/user_administration/domain/usecases/set_user_active.dart';
import '../features/user_administration/presentation/bloc/password_change/password_change_cubit.dart';
import '../features/user_administration/presentation/bloc/user_change/user_change_cubit.dart';
import '../features/user_administration/presentation/bloc/user_list/user_list_cubit.dart';
import '../features/webrtc/data/datasources/ice_configuration_remote_data_source.dart';
import '../features/webrtc/data/flutter_webrtc_peer_client.dart';
import '../features/webrtc/data/flutter_webrtc_remote_video_renderer.dart';
import '../features/webrtc/data/repositories/ice_configuration_repository_impl.dart';
import '../features/webrtc/domain/client/webrtc_peer_client.dart';
import '../features/webrtc/domain/entities/webrtc_ice_configuration.dart';
import '../features/webrtc/domain/repositories/ice_configuration_repository.dart';
import '../features/webrtc/domain/services/remote_session_ice_configurations.dart';
import '../features/webrtc/presentation/bloc/webrtc_session/webrtc_session_bloc.dart';
import '../features/webrtc/presentation/remote_screen/remote_video_renderer.dart';
import 'console/device_board/device_board_cubit.dart';
import 'console/device_detail/device_detail_cubit.dart';
import 'console/technician_console_coordinator.dart';

/// Composition root.
///
/// Every dependency is built here and injected explicitly. There is no service
/// locator, so tests can replace any piece with a fake.
class AppDependencies {
  AppDependencies({
    required this.config,
    required this.authRepository,
    required this.deviceRepository,
    required this.deviceApplicationsRepository,
    required this.deviceAdministrationRepository,
    required this.userAdministrationRepository,
    required this.supportRequestRepository,
    required this.remoteSessionRepository,
    required this.remoteSessionHistoryRepository,
    required this.pendingRemoteSessionCloseStore,
    required this.technicianRealtimeClient,
    required this.technicianSignalingClient,
    required this.webRtcPeerClient,
    required this.iceConfigurationRepository,
    required this.remoteVideoRendererFactory,
    this.localCalendar = const SystemLocalCalendar(),
  });

  /// Wiring used by the running application.
  ///
  /// A single [ApiClient] and a single token storage are shared by every
  /// feature: the User JWT is persisted in exactly one place, and features
  /// other than `auth` only get read access to it through [UserTokenProvider].
  ///
  /// [config] is required on purpose: it comes from the build defines, already
  /// checked (see `resolveBuildConfiguration`), and there is no other place a
  /// backend URL could come from.
  factory AppDependencies.production({required AppConfig config}) {
    late final AuthRepositoryImpl authRepository;
    final ApiClient apiClient = RejectedTokenReporter(
      client: DioApiClient(config: config),
      onTokenRejected: (token) => authRepository.tokenRejected(token),
    );
    authRepository = AuthRepositoryImpl(
      remoteDataSource: AuthRemoteDataSourceImpl(apiClient: apiClient),
      tokenStorage: BrowserUserTokenStorage(),
    );
    final UserTokenProvider tokenProvider = authRepository;

    // The single Socket.IO connection of the application. It is built once and
    // handed out under two ports — realtime and signaling — so that domain
    // notifications, `remote-session:join` and the `webrtc:*` relay all travel
    // over one `/technicians` socket, exactly like one browser tab should.
    //
    // Socket.IO reads the same single token storage as REST, through the same
    // read-only port: the User JWT is never duplicated.
    final realtimeClient = TechnicianRealtimeClientImpl(
      config: config,
      tokenProvider: tokenProvider,
    );

    return AppDependencies(
      config: config,
      authRepository: authRepository,
      technicianRealtimeClient: realtimeClient,
      technicianSignalingClient: TechnicianSignalingClientImpl(
        transport: realtimeClient,
      ),
      deviceRepository: DeviceRepositoryImpl(
        remoteDataSource: DevicesRemoteDataSourceImpl(apiClient: apiClient),
        tokenProvider: tokenProvider,
      ),
      deviceApplicationsRepository: DeviceApplicationsRepositoryImpl(
        remoteDataSource: DeviceApplicationsRemoteDataSourceImpl(
          apiClient: apiClient,
        ),
        tokenProvider: tokenProvider,
      ),
      deviceAdministrationRepository: DeviceAdministrationRepositoryImpl(
        remoteDataSource: DeviceAdministrationRemoteDataSourceImpl(
          apiClient: apiClient,
        ),
        tokenProvider: tokenProvider,
      ),
      userAdministrationRepository: UserAdministrationRepositoryImpl(
        remoteDataSource: UserAdministrationRemoteDataSourceImpl(
          apiClient: apiClient,
        ),
        tokenProvider: tokenProvider,
      ),
      supportRequestRepository: SupportRequestRepositoryImpl(
        remoteDataSource: SupportRemoteDataSourceImpl(apiClient: apiClient),
        tokenProvider: tokenProvider,
      ),
      remoteSessionRepository: RemoteSessionRepositoryImpl(
        remoteDataSource: RemoteSessionsRemoteDataSourceImpl(
          apiClient: apiClient,
        ),
        tokenProvider: tokenProvider,
      ),
      remoteSessionHistoryRepository: RemoteSessionHistoryRepositoryImpl(
        remoteDataSource: RemoteSessionHistoryRemoteDataSourceImpl(
          apiClient: apiClient,
        ),
        tokenProvider: tokenProvider,
      ),
      // Remote session ids only — never the token — so that FINALIZAR stays
      // final across an F5 or a browser restart.
      pendingRemoteSessionCloseStore: BrowserPendingRemoteSessionCloseStore(),
      // The only implementation that knows `flutter_webrtc` exists.
      webRtcPeerClient: const FlutterWebRtcPeerClient(),
      iceConfigurationRepository: IceConfigurationRepositoryImpl(
        remoteDataSource: IceConfigurationRemoteDataSourceImpl(
          apiClient: apiClient,
        ),
        tokenProvider: tokenProvider,
      ),
      // The only renderer that knows `RTCVideoRenderer` and `RTCVideoView`.
      remoteVideoRendererFactory: FlutterWebRtcRemoteVideoRenderer.new,
    );
  }

  final AppConfig config;
  final AuthRepository authRepository;
  final DeviceRepository deviceRepository;

  /// `GET /devices/:id/applications`, asked for only where it is shown.
  final DeviceApplicationsRepository deviceApplicationsRepository;

  /// The writes on devices. Apart from [deviceRepository], which only reads, and
  /// used by nothing but the console of an `admin`.
  final DeviceAdministrationRepository deviceAdministrationRepository;

  /// The accounts. Like the one above, only for the console of an `admin`.
  final UserAdministrationRepository userAdministrationRepository;
  final SupportRequestRepository supportRequestRepository;
  final RemoteSessionRepository remoteSessionRepository;

  /// `GET /remote-sessions/history`. Read only, and separate from
  /// [remoteSessionRepository]: a history row is never a live session.
  final RemoteSessionHistoryRepository remoteSessionHistoryRepository;

  /// The technician's time zone: how history dates are shown and where a
  /// picked day starts. Replaceable in tests to pin a zone.
  final LocalCalendar localCalendar;

  /// Where the sessions finalized here wait for their close to be confirmed.
  final PendingRemoteSessionCloseStore pendingRemoteSessionCloseStore;

  /// Single `/technicians` connection of the application.
  ///
  /// It is shared by the realtime BLoCs and the console coordinator, so there
  /// is exactly one socket and exactly one owner of its lifecycle.
  final TechnicianRealtimeClient technicianRealtimeClient;

  /// `webrtc:*` relay, over that same connection.
  ///
  /// This is the whole API the `RTCPeerConnection` layer needs: it knows
  /// nothing about Socket.IO, the BLoCs or the gateway.
  final TechnicianSignalingClient technicianSignalingClient;

  /// Builds the peer connections. Replaceable by a fake in tests, which is how
  /// the whole negotiation is exercised without a browser.
  final WebRtcPeerClient webRtcPeerClient;

  /// `GET /remote-sessions/:id/ice-config`: the STUN/TURN servers of each
  /// negotiation, with credentials that expire.
  final IceConfigurationRepository iceConfigurationRepository;

  /// Builds the renderer of the tablet's screen, one per remote screen
  /// surface. Replaceable by a fake in tests, where no browser can decode
  /// video.
  final RemoteVideoRendererFactory remoteVideoRendererFactory;

  late final LogIn logIn = LogIn(repository: authRepository);
  late final RestoreSession restoreSession = RestoreSession(
    repository: authRepository,
  );
  late final LogOut logOut = LogOut(repository: authRepository);
  late final VerifySession verifySession = VerifySession(
    repository: authRepository,
  );

  late final LoadDevices loadDevices = LoadDevices(
    repository: deviceRepository,
  );
  late final LoadDeviceApplications loadDeviceApplications =
      LoadDeviceApplications(repository: deviceApplicationsRepository);
  late final CreateDevice createDevice = CreateDevice(
    repository: deviceAdministrationRepository,
  );
  late final UpdateDevice updateDevice = UpdateDevice(
    repository: deviceAdministrationRepository,
  );
  late final SetDeviceEnabled setDeviceEnabled = SetDeviceEnabled(
    repository: deviceAdministrationRepository,
  );
  late final IssueEnrollmentCode issueEnrollmentCode = IssueEnrollmentCode(
    repository: deviceAdministrationRepository,
  );
  late final DeleteDevice deleteDevice = DeleteDevice(
    repository: deviceAdministrationRepository,
  );
  late final IsDeviceListed isDeviceListed = IsDeviceListed(
    repository: deviceRepository,
  );
  late final LoadUsers loadUsers = LoadUsers(
    repository: userAdministrationRepository,
  );
  late final CreateUser createUser = CreateUser(
    repository: userAdministrationRepository,
  );
  late final SetUserActive setUserActive = SetUserActive(
    repository: userAdministrationRepository,
  );
  late final ChangeUserPassword changeUserPassword = ChangeUserPassword(
    repository: userAdministrationRepository,
  );
  late final DeleteUser deleteUser = DeleteUser(
    repository: userAdministrationRepository,
  );
  late final IsUserListed isUserListed = IsUserListed(
    repository: userAdministrationRepository,
  );
  late final LoadSupportRequests loadSupportRequests = LoadSupportRequests(
    repository: supportRequestRepository,
  );
  late final AssignSupportRequest assignSupportRequest = AssignSupportRequest(
    repository: supportRequestRepository,
  );

  late final LoadCurrentRemoteSession loadCurrentRemoteSession =
      LoadCurrentRemoteSession(repository: remoteSessionRepository);
  late final CreateRemoteSession createRemoteSession = CreateRemoteSession(
    repository: remoteSessionRepository,
  );
  late final ActivateRemoteSession activateRemoteSession =
      ActivateRemoteSession(repository: remoteSessionRepository);
  late final CloseRemoteSession closeRemoteSession = CloseRemoteSession(
    repository: remoteSessionRepository,
  );
  late final LoadRemoteSession loadRemoteSession = LoadRemoteSession(
    repository: remoteSessionRepository,
  );

  late final LoadRemoteSessionHistory loadRemoteSessionHistory =
      LoadRemoteSessionHistory(repository: remoteSessionHistoryRepository);

  /// Global session coordinator, already asked to restore a stored session.
  UserSessionBloc createUserSessionBloc() => UserSessionBloc(
    restoreSession: restoreSession,
    logOut: logOut,
    verifySession: verifySession,
  )..add(const UserSessionStarted());

  LoginCubit createLoginCubit({
    required SessionEstablished onSessionEstablished,
  }) => LoginCubit(logIn: logIn, onSessionEstablished: onSessionEstablished);

  /// Device list of the console, already asked for its first load.
  DevicesBloc createDevicesBloc() =>
      DevicesBloc(loadDevices: loadDevices)..add(const DevicesRequested());

  /// Support request queue of the console, already asked for its first load.
  ///
  /// It is created independently from [createDevicesBloc] so that a failure in
  /// one list never blocks the other.
  SupportRequestsBloc createSupportRequestsBloc() => SupportRequestsBloc(
    loadSupportRequests: loadSupportRequests,
    assignSupportRequest: assignSupportRequest,
  )..add(const SupportRequestsRequested());

  /// Remote session of the signed-in technician.
  ///
  /// No first load is triggered here: the coordinator asks for it when the user
  /// session is authenticated, which is the only moment the answer means
  /// anything.
  /// No activation is triggered here either: the coordinator decides it, once
  /// the peer connection and the `control` channel are both usable.
  RemoteSessionBloc createRemoteSessionBloc() => RemoteSessionBloc(
    loadCurrentRemoteSession: loadCurrentRemoteSession,
    createRemoteSession: createRemoteSession,
    activateRemoteSession: activateRemoteSession,
    closeRemoteSession: closeRemoteSession,
    loadRemoteSession: loadRemoteSession,
    pendingCloseStore: pendingRemoteSessionCloseStore,
  );

  TechnicianRealtimeBloc createTechnicianRealtimeBloc() =>
      TechnicianRealtimeBloc(client: technicianRealtimeClient);

  SignalingJoinBloc createSignalingJoinBloc() =>
      SignalingJoinBloc(client: technicianRealtimeClient);

  /// WebRTC negotiation of the console.
  ///
  /// No negotiation is triggered here: the coordinator asks for one when the
  /// session, the room and the tablet are all ready, which is the only moment
  /// an offer would reach anybody.
  ///
  /// Its ICE configurations are its own: the credentials kept in memory live as
  /// long as the console of one signed-in technician, and never longer.
  WebRtcSessionBloc createWebRtcSessionBloc() => WebRtcSessionBloc(
    peerClient: webRtcPeerClient,
    signalingClient: technicianSignalingClient,
    iceConfigurations: RemoteSessionIceConfigurations(
      repository: iceConfigurationRepository,
      whenBackendHasNone: WebRtcIceConfiguration.fromStunUrl(
        config.normalizedWebRtcStunUrl,
      ),
    ),
  );

  /// What the console can say about the tablet's screen. It only reads the
  /// other BLoCs and `remote-session:peer-joined`; it never writes to them.
  RemoteTransmissionCubit createRemoteTransmissionCubit({
    required RemoteSessionBloc remoteSessionBloc,
    required WebRtcSessionBloc webRtcSessionBloc,
    required TechnicianRealtimeBloc technicianRealtimeBloc,
    required DevicesBloc devicesBloc,
    required SignalingJoinBloc signalingJoinBloc,
  }) => RemoteTransmissionCubit(
    remoteSessionBloc: remoteSessionBloc,
    webRtcSessionBloc: webRtcSessionBloc,
    technicianRealtimeBloc: technicianRealtimeBloc,
    devicesBloc: devicesBloc,
    signalingJoinBloc: signalingJoinBloc,
    peerJoined: technicianRealtimeClient.peerJoined,
  );

  /// Device board of the console: rows, activity summary, search and filter,
  /// all derived from the three BLoCs that read REST. It makes no request of
  /// its own.
  DeviceBoardCubit createDeviceBoardCubit({
    required DevicesBloc devicesBloc,
    required SupportRequestsBloc supportRequestsBloc,
    required RemoteSessionBloc remoteSessionBloc,
    required String technicianId,
  }) => DeviceBoardCubit(
    devicesBloc: devicesBloc,
    supportRequestsBloc: supportRequestsBloc,
    remoteSessionBloc: remoteSessionBloc,
    technicianId: technicianId,
  );

  /// History of assistances of the console.
  ///
  /// Nothing is read here: the first read happens when the technician opens
  /// the history. It follows [remoteSessionBloc] only to know that the
  /// technician's own session changed — it never writes to it.
  ///
  /// [canFilterByTechnician] is the `admin` scope of the contract; it only
  /// shapes the UI, the backend decides from the token.
  RemoteSessionHistoryBloc createRemoteSessionHistoryBloc({
    required RemoteSessionBloc remoteSessionBloc,
    required bool canFilterByTechnician,
  }) => RemoteSessionHistoryBloc(
    loadHistory: loadRemoteSessionHistory,
    calendar: localCalendar,
    canFilterByTechnician: canFilterByTechnician,
    invalidations: ownSessionChanges(remoteSessionBloc.stream),
  );

  /// Which device the detail shows. Derived from [deviceBoardCubit] only; it
  /// makes no request of its own.
  DeviceDetailCubit createDeviceDetailCubit({
    required DeviceBoardCubit deviceBoardCubit,
  }) => DeviceDetailCubit(deviceBoardCubit: deviceBoardCubit);

  /// History of one device, for its detail.
  ///
  /// The same BLoC as the general history, scoped from the start to
  /// [device] — `deviceId`, its internal UUID — so its first and every later
  /// request carry that filter and paging stays the backend's. One is created
  /// each time a device detail opens and closed when it closes, so a late
  /// answer for a previous device goes nowhere.
  ///
  /// [remoteSessionBloc] is followed from its *current* state, so a detail
  /// opened during an assistance does not take that assistance for a change.
  RemoteSessionHistoryBloc createDeviceHistoryBloc({
    required HistoryDeviceFilter device,
    required RemoteSessionBloc remoteSessionBloc,
    required bool canFilterByTechnician,
  }) => RemoteSessionHistoryBloc(
    loadHistory: loadRemoteSessionHistory,
    calendar: localCalendar,
    canFilterByTechnician: canFilterByTechnician,
    initialFilters: RemoteSessionHistoryFilters(device: device),
    invalidations: ownSessionChanges(
      remoteSessionBloc.stream,
      initial: remoteSessionBloc.state,
    ),
  );

  /// The applications of one device, for whoever shows them. Nothing is read
  /// here, and a late answer goes away with the cubit.
  DeviceApplicationsCubit createDeviceApplicationsCubit(String deviceId) =>
      DeviceApplicationsCubit(
        deviceId: deviceId,
        loadDeviceApplications: loadDeviceApplications,
      );

  /// One administrative change of a device, for the dialog that asks for it.
  ///
  /// [onDevicesChanged] reads `GET /devices` again: the cubit never touches the
  /// list itself.
  DeviceChangeCubit createDeviceChangeCubit({
    required void Function() onDevicesChanged,
  }) => DeviceChangeCubit(
    createDevice: createDevice,
    updateDevice: updateDevice,
    setDeviceEnabled: setDeviceEnabled,
    loadDevices: loadDevices,
    onDevicesChanged: onDevicesChanged,
  );

  /// One activation code, for the dialog that shows it. Nothing is asked for
  /// here, and the code goes away with the cubit.
  EnrollmentCodeCubit createEnrollmentCodeCubit({
    required String deviceId,
    required void Function() onDevicesChanged,
  }) => EnrollmentCodeCubit(
    deviceId: deviceId,
    issueEnrollmentCode: issueEnrollmentCode,
    onDevicesChanged: onDevicesChanged,
  );

  /// The deletion of [device], for the dialog that confirms it.
  ///
  /// [onDevicesChanged] reads `GET /devices` again. When the answer is lost, the
  /// cubit reads it once more by itself to find out whether it was deleted.
  DeletionCubit createDeviceDeletionCubit({
    required Device device,
    required void Function() onDevicesChanged,
  }) => DeletionCubit(
    delete: () => deleteDevice(device),
    isStillListed: () => isDeviceListed(device),
    onListChanged: onDevicesChanged,
  );

  /// The accounts, for the administration. Nothing is read until it is shown.
  UserListCubit createUserListCubit() => UserListCubit(loadUsers: loadUsers);

  /// One administrative change of an account, for the dialog that asks for it.
  ///
  /// [onUsersChanged] reads `GET /auth/users` again.
  UserChangeCubit createUserChangeCubit({
    required void Function() onUsersChanged,
  }) => UserChangeCubit(
    createUser: createUser,
    setUserActive: setUserActive,
    onUsersChanged: onUsersChanged,
  );

  /// One change of the password of [user], for the dialog that asks for it.
  ///
  /// [onUsersChanged] reads `GET /auth/users` again. [onOwnPasswordChanged]
  /// is told when [isOwnAccount] and the backend revoked the session that asked.
  PasswordChangeCubit createPasswordChangeCubit({
    required AdministeredUser user,
    required bool isOwnAccount,
    required void Function() onUsersChanged,
    required void Function({required bool isRevocationIncomplete})
    onOwnPasswordChanged,
  }) => PasswordChangeCubit(
    changeUserPassword: changeUserPassword,
    user: user,
    isOwnAccount: isOwnAccount,
    onUsersChanged: onUsersChanged,
    onOwnPasswordChanged: onOwnPasswordChanged,
  );

  /// The deletion of [user], for the dialog that confirms it.
  ///
  /// [onUsersChanged] reads `GET /auth/users` again. When the answer is lost, the
  /// cubit looks for the account by its email to find out whether it was
  /// deleted.
  DeletionCubit createUserDeletionCubit({
    required AdministeredUser user,
    required void Function() onUsersChanged,
  }) => DeletionCubit(
    delete: () => deleteUser(user),
    isStillListed: () => isUserListed(user),
    onListChanged: onUsersChanged,
  );

  /// Rules that only exist at the level of the whole console.
  TechnicianConsoleCoordinator createConsoleCoordinator({
    required UserSessionBloc userSessionBloc,
    required RemoteSessionBloc remoteSessionBloc,
    required TechnicianRealtimeBloc technicianRealtimeBloc,
    required SignalingJoinBloc signalingJoinBloc,
    required SupportRequestsBloc supportRequestsBloc,
    required DevicesBloc devicesBloc,
    required WebRtcSessionBloc webRtcSessionBloc,
  }) => TechnicianConsoleCoordinator(
    userSessionBloc: userSessionBloc,
    remoteSessionBloc: remoteSessionBloc,
    technicianRealtimeBloc: technicianRealtimeBloc,
    signalingJoinBloc: signalingJoinBloc,
    supportRequestsBloc: supportRequestsBloc,
    devicesBloc: devicesBloc,
    webRtcSessionBloc: webRtcSessionBloc,
    realtimeClient: technicianRealtimeClient,
    signalingClient: technicianSignalingClient,
    storedSessionChanges: authRepository.storedSessionChanges,
  );
}
