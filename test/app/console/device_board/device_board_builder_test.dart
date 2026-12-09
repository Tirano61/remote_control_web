import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/console/device_board/device_board_builder.dart';
import 'package:remote_control_web/app/console/device_board/device_board_entry.dart';
import 'package:remote_control_web/features/devices/domain/entities/device.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_ended_by.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/support/domain/entities/support_request.dart';
import 'package:remote_control_web/features/support/domain/entities/support_request_status.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/remote_session_test_doubles.dart';

const String otherTechnicianId = '99999999-8888-7777-6666-555555555555';
const String deviceB = '660e8400-e29b-41d4-a716-446655440001';

void main() {
  List<DeviceBoardEntry> build({
    required List<Device> devices,
    List<SupportRequest>? requests = const [],
    RemoteSession? liveSession,
    bool isSessionVerified = true,
  }) => buildDeviceBoard(
    devices: devices,
    requests: requests,
    liveSession: liveSession,
    isSessionVerified: isSessionVerified,
    technicianId: technicianId,
  );

  group('rows', () {
    test('one row per device, in the backend order', () {
      final entries = build(
        devices: [
          buildDevice(id: 'b', publicId: '222-222-222'),
          buildDevice(id: 'a', publicId: '111-111-111'),
        ],
      );

      expect(entries.map((e) => e.id), ['b', 'a']);
      expect(entries.every((e) => e.assistance == DeviceAssistance.none), true);
      expect(entries.every((e) => e.action == DeviceBoardAction.none), true);
    });

    test('a duplicated device is shown once, the first copy wins', () {
      final entries = build(
        devices: [
          buildDevice(id: 'a', name: 'Nueva', isOnline: true),
          buildDevice(id: 'a', name: 'Vieja', isOnline: false),
        ],
      );

      expect(entries, hasLength(1));
      expect(entries.single.device.name, 'Nueva');
      expect(entries.single.isOnline, isTrue);
    });

    test('presence is the one GET /devices answered, never the request', () {
      final entries = build(
        devices: [buildDevice(isOnline: false)],
        requests: [buildSupportRequest(isDeviceOnline: true)],
      );

      expect(entries.single.isOnline, isFalse);
    });
  });

  group('ONLINE grants nothing', () {
    test('an online device without a request offers no action', () {
      final entry = build(devices: [buildDevice(isOnline: true)]).single;

      expect(entry.assistance, DeviceAssistance.none);
      expect(entry.action, DeviceBoardAction.none);
      expect(entry.canTakeRequest, isFalse);
    });
  });

  group('support requests', () {
    test('WAITING offers TOMAR SOLICITUD only while online', () {
      final online = build(
        devices: [buildDevice(isOnline: true)],
        requests: [buildSupportRequest()],
      ).single;
      final offline = build(
        devices: [buildDevice(isOnline: false)],
        requests: [buildSupportRequest(isDeviceOnline: false)],
      ).single;

      expect(online.assistance, DeviceAssistance.waiting);
      expect(online.action, DeviceBoardAction.takeRequest);
      expect(online.canTakeRequest, isTrue);
      expect(offline.action, DeviceBoardAction.takeRequest);
      expect(offline.canTakeRequest, isFalse);
    });

    test('ASSIGNED to me waits for the user of the tablet', () {
      final entry = build(
        devices: [buildDevice()],
        requests: [
          buildSupportRequest(
            status: SupportRequestStatus.assigned,
            technician: technicianId,
          ),
        ],
      ).single;

      expect(entry.assistance, DeviceAssistance.assignedToMe);
      expect(entry.action, DeviceBoardAction.none);
    });

    test('ACCEPTED by me offers INICIAR ASISTENCIA', () {
      final entry = build(
        devices: [buildDevice()],
        requests: [
          buildSupportRequest(
            status: SupportRequestStatus.accepted,
            technician: technicianId,
          ),
        ],
      ).single;

      expect(entry.assistance, DeviceAssistance.acceptedByMe);
      expect(entry.action, DeviceBoardAction.startAssistance);
      expect(entry.request?.id, requestId);
    });

    test('a request owned by another technician offers nothing', () {
      for (final status in [
        SupportRequestStatus.assigned,
        SupportRequestStatus.accepted,
      ]) {
        final entry = build(
          devices: [buildDevice()],
          requests: [
            buildSupportRequest(status: status, technician: otherTechnicianId),
          ],
        ).single;

        expect(entry.assistance, DeviceAssistance.withOtherTechnician);
        expect(entry.action, DeviceBoardAction.none);
        expect(entry.hasLiveSession, isFalse);
      }
    });

    test('terminal requests are not an assistance state', () {
      for (final status in [
        SupportRequestStatus.rejected,
        SupportRequestStatus.cancelled,
        SupportRequestStatus.completed,
        SupportRequestStatus.fromWire('SOMETHING_NEW'),
      ]) {
        final entry = build(
          devices: [buildDevice()],
          requests: [
            buildSupportRequest(status: status, technician: technicianId),
          ],
        ).single;

        expect(entry.assistance, DeviceAssistance.none, reason: '$status');
        expect(entry.request, isNull);
      }
    });

    test('with two active requests listed, the newest wins whatever order', () {
      final older = buildSupportRequest(
        id: 'old',
        createdAt: DateTime.utc(2026, 3, 11, 9),
      );
      final newer = buildSupportRequest(
        id: 'new',
        status: SupportRequestStatus.assigned,
        technician: technicianId,
        createdAt: DateTime.utc(2026, 3, 11, 10),
      );

      for (final order in [
        [older, newer],
        [newer, older],
      ]) {
        final entry = build(devices: [buildDevice()], requests: order).single;
        expect(entry.request?.id, 'new');
        expect(entry.assistance, DeviceAssistance.assignedToMe);
      }
    });

    test('requests are matched to their own device only', () {
      final entries = build(
        devices: [buildDevice(), buildDevice(id: deviceB, publicId: '222')],
        requests: [buildSupportRequest(onDevice: deviceB)],
      );

      expect(entries[0].assistance, DeviceAssistance.none);
      expect(entries[1].assistance, DeviceAssistance.waiting);
    });

    test('an unknown queue never claims a state', () {
      final entry = build(devices: [buildDevice()], requests: null).single;

      expect(entry.assistance, DeviceAssistance.none);
      expect(entry.request, isNull);
    });
  });

  group('live session', () {
    final accepted = buildSupportRequest(
      status: SupportRequestStatus.accepted,
      technician: technicianId,
    );

    test('CONNECTING is shown as connecting, with VER ASISTENCIA', () {
      final entry = build(
        devices: [buildDevice()],
        requests: [accepted],
        liveSession: buildRemoteSession(),
      ).single;

      expect(entry.assistance, DeviceAssistance.connecting);
      expect(entry.hasLiveSession, isTrue);
      expect(entry.action, DeviceBoardAction.viewAssistance);
    });

    test('ACTIVE and verified is EN ASISTENCIA', () {
      final entry = build(
        devices: [buildDevice()],
        requests: [accepted],
        liveSession: buildRemoteSession(status: RemoteSessionStatus.active),
      ).single;

      expect(entry.assistance, DeviceAssistance.inAssistance);
      expect(entry.action, DeviceBoardAction.viewAssistance);
    });

    test('ACTIVE but not verified is not confirmed', () {
      final entry = build(
        devices: [buildDevice()],
        requests: [accepted],
        liveSession: buildRemoteSession(status: RemoteSessionStatus.active),
        isSessionVerified: false,
      ).single;

      expect(entry.assistance, DeviceAssistance.unverified);
      expect(entry.hasLiveSession, isTrue);
    });

    test('a CLOSED session is never shown as an assistance', () {
      final entry = build(
        devices: [buildDevice()],
        requests: const [],
        liveSession: buildRemoteSession(
          status: RemoteSessionStatus.closed,
          endedBy: RemoteSessionEndedBy.system,
          endedAt: DateTime.utc(2026, 3, 11, 9, 40),
        ),
      ).single;

      expect(entry.assistance, DeviceAssistance.none);
      expect(entry.hasLiveSession, isFalse);
      expect(entry.action, DeviceBoardAction.none);
    });

    test('only the device of the session is in assistance', () {
      final entries = build(
        devices: [buildDevice(), buildDevice(id: deviceB, publicId: '222')],
        liveSession: buildRemoteSession(status: RemoteSessionStatus.active),
      );

      expect(entries[0].assistance, DeviceAssistance.inAssistance);
      expect(entries[1].assistance, DeviceAssistance.none);
    });

    test('without a device block, the session is placed by its request', () {
      final withoutDevice = RemoteSession(
        id: remoteSessionId,
        supportRequestId: requestId,
        status: RemoteSessionStatus.active,
        createdAt: DateTime.utc(2026, 3, 11, 9, 33),
      );
      final entries = build(
        devices: [buildDevice(), buildDevice(id: deviceB, publicId: '222')],
        requests: [
          buildSupportRequest(
            onDevice: deviceB,
            status: SupportRequestStatus.accepted,
            technician: technicianId,
          ),
        ],
        liveSession: withoutDevice,
      );

      expect(entries[0].assistance, DeviceAssistance.none);
      expect(entries[1].assistance, DeviceAssistance.inAssistance);
    });

    test('an ACCEPTED request elsewhere waits for the open session to end', () {
      final entries = build(
        devices: [buildDevice(), buildDevice(id: deviceB, publicId: '222')],
        requests: [
          buildSupportRequest(
            id: 'second',
            onDevice: deviceB,
            status: SupportRequestStatus.accepted,
            technician: technicianId,
          ),
        ],
        liveSession: buildRemoteSession(status: RemoteSessionStatus.active),
      );

      expect(entries[1].assistance, DeviceAssistance.acceptedByMe);
      expect(entries[1].blockedByOwnSession, isTrue);
      expect(entries[1].action, DeviceBoardAction.none);
    });
  });
}
