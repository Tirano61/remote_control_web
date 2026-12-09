import 'package:equatable/equatable.dart';

import '../../../features/devices/domain/entities/device.dart';
import '../../../features/support/domain/entities/support_request.dart';

/// What is going on between the console and one device, as far as the backend
/// lets this technician know.
///
/// Every value is read from REST — `GET /support-requests` and
/// `GET /remote-sessions/current` — never from a realtime event. Only the live
/// session of the signed-in technician is visible: the backend does not expose
/// anybody else's, so [withOtherTechnician] says "another technician owns the
/// request", not "another technician is connected".
enum DeviceAssistance {
  /// No active support request and no live session of this technician.
  none,

  /// The tablet asked for help and nobody took it yet (`WAITING`).
  waiting,

  /// This technician took it; the user has not answered yet (`ASSIGNED`).
  assignedToMe,

  /// The user authorised this technician (`ACCEPTED`) and no session exists
  /// yet. `ACCEPTED` does not imply a session.
  acceptedByMe,

  /// Another technician owns the request (`ASSIGNED` or `ACCEPTED`).
  withOtherTechnician,

  /// This technician's session is `CONNECTING`.
  connecting,

  /// This technician's session is `ACTIVE` and the last read confirmed it.
  inAssistance,

  /// This technician's session is `ACTIVE` on screen, but the last read of
  /// `GET /remote-sessions/current` failed: nothing says the backend still
  /// holds it.
  unverified;

  /// A live session of this technician (`CONNECTING` or `ACTIVE`) is on this
  /// device. A `CLOSED` session never produces one of these values.
  bool get hasLiveSession =>
      this == connecting || this == inAssistance || this == unverified;
}

/// The single action the board offers for a device.
///
/// Every one of them is an existing flow of the console; none skips the
/// request → acceptance on the tablet → session sequence.
enum DeviceBoardAction {
  /// Nothing to do from here. In particular an ONLINE device with no request
  /// offers nothing: being connected authorises nothing.
  none,

  /// `POST /support-requests/:id/assign` on the device's `WAITING` request.
  takeRequest,

  /// `POST /remote-sessions` for the request the tablet accepted.
  startAssistance,

  /// Brings the open assistance of this device into view.
  viewAssistance,
}

/// One row of the device board: a device plus what this technician knows about
/// its assistance.
class DeviceBoardEntry extends Equatable {
  const DeviceBoardEntry({
    required this.device,
    this.assistance = DeviceAssistance.none,
    this.request,
    this.blockedByOwnSession = false,
  });

  /// As returned by `GET /devices`. Its `isOnline` is the only presence the
  /// board shows.
  final Device device;

  final DeviceAssistance assistance;

  /// The active support request of the device, when there is one.
  final SupportRequest? request;

  /// The tablet accepted this technician, but the technician already has a
  /// live session on another device. The backend allows one at a time, so the
  /// request can only be started once that one ends.
  final bool blockedByOwnSession;

  String get id => device.id;

  bool get isOnline => device.isOnline;

  bool get hasLiveSession => assistance.hasLiveSession;

  DeviceBoardAction get action => switch (assistance) {
    DeviceAssistance.connecting ||
    DeviceAssistance.inAssistance ||
    DeviceAssistance.unverified => DeviceBoardAction.viewAssistance,
    DeviceAssistance.acceptedByMe when !blockedByOwnSession =>
      DeviceBoardAction.startAssistance,
    DeviceAssistance.waiting => DeviceBoardAction.takeRequest,
    _ => DeviceBoardAction.none,
  };

  /// Whether [DeviceBoardAction.takeRequest] could succeed right now.
  ///
  /// A UI hint only: the backend refuses an assignment on an offline device or
  /// a request that already moved on.
  bool get canTakeRequest =>
      action == DeviceBoardAction.takeRequest &&
      isOnline &&
      (request?.looksAssignable ?? false);

  @override
  List<Object?> get props => [device, assistance, request, blockedByOwnSession];
}
