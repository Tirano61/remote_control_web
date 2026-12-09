import '../../../features/devices/domain/entities/device.dart';
import '../../../features/remote_session/domain/entities/remote_session.dart';
import '../../../features/support/domain/entities/support_request.dart';
import '../../../features/support/domain/entities/support_request_status.dart';
import 'device_board_entry.dart';

/// Combines what three independent features know into one row per device.
///
/// Pure and synchronous: it reads the latest answers of `GET /devices`,
/// `GET /support-requests` and `GET /remote-sessions/current` and derives the
/// rows from them, so it can never hold a presence or a session state of its
/// own that could contradict those reads.
///
/// * [devices] decides which rows exist and their presence. A device id that
///   appears twice is shown once — the first occurrence wins, which is the
///   newest one in the backend's `createdAt DESC` order.
/// * [requests] is `null` when the support queue is not known (not loaded yet,
///   or failed): no row then claims "sin solicitud".
/// * [liveSession] must be the technician's session only while it is
///   `CONNECTING` or `ACTIVE`. A `CLOSED` one — or one FINALIZAR is closing —
///   is ignored even if passed, so a closed session never looks controllable.
/// * [technicianId] comes from the authenticated backend identity and only
///   decides what to display.
List<DeviceBoardEntry> buildDeviceBoard({
  required List<Device> devices,
  required List<SupportRequest>? requests,
  required RemoteSession? liveSession,
  required bool isSessionVerified,
  required String technicianId,
}) {
  final session = (liveSession != null && liveSession.isLive)
      ? liveSession
      : null;
  final activeByDevice = _activeRequestByDevice(requests ?? const []);
  final sessionDeviceId = session == null
      ? null
      : session.device?.id ??
            _deviceOfRequest(requests ?? const [], session.supportRequestId);

  final seen = <String>{};
  final entries = <DeviceBoardEntry>[];
  for (final device in devices) {
    if (!seen.add(device.id)) continue;
    final request = activeByDevice[device.id];

    if (session != null && device.id == sessionDeviceId) {
      entries.add(
        DeviceBoardEntry(
          device: device,
          request: request,
          assistance: session.isConnecting
              ? DeviceAssistance.connecting
              : isSessionVerified
              ? DeviceAssistance.inAssistance
              : DeviceAssistance.unverified,
        ),
      );
      continue;
    }

    final assistance = request == null
        ? DeviceAssistance.none
        : _assistanceOf(request, technicianId);
    entries.add(
      DeviceBoardEntry(
        device: device,
        request: request,
        assistance: assistance,
        blockedByOwnSession:
            assistance == DeviceAssistance.acceptedByMe && session != null,
      ),
    );
  }
  return List.unmodifiable(entries);
}

DeviceAssistance _assistanceOf(SupportRequest request, String technicianId) {
  if (request.status == SupportRequestStatus.waiting) {
    return DeviceAssistance.waiting;
  }
  if (!request.isAssignedTo(technicianId)) {
    return DeviceAssistance.withOtherTechnician;
  }
  return request.status == SupportRequestStatus.accepted
      ? DeviceAssistance.acceptedByMe
      : DeviceAssistance.assignedToMe;
}

/// The active request of each device.
///
/// The backend keeps at most one per device. Should two ever be listed — two
/// copies of the same row, or a response read across a transition — the most
/// recent `createdAt` wins, so the outcome does not depend on the order of the
/// list.
Map<String, SupportRequest> _activeRequestByDevice(
  List<SupportRequest> requests,
) {
  final result = <String, SupportRequest>{};
  for (final request in requests) {
    if (!request.isActive) continue;
    final known = result[request.deviceId];
    if (known == null || request.createdAt.isAfter(known.createdAt)) {
      result[request.deviceId] = request;
    }
  }
  return result;
}

String? _deviceOfRequest(List<SupportRequest> requests, String requestId) {
  for (final request in requests) {
    if (request.id == requestId) return request.deviceId;
  }
  return null;
}
