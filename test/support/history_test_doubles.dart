import 'dart:async';

import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_ended_by.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_entry.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_page.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_request.dart';
import 'package:remote_control_web/features/remote_session_history/domain/repositories/remote_session_history_repository.dart';
import 'package:remote_control_web/features/remote_session_history/domain/time/local_calendar.dart';

/// Scripted [RemoteSessionHistoryRepository].
///
/// By default every request answers an empty page at once. A test can script
/// a [responder], or hold requests with [holdRequests] and answer each one by
/// hand, in any order, to reproduce late answers.
class FakeRemoteSessionHistoryRepository
    implements RemoteSessionHistoryRepository {
  FakeRemoteSessionHistoryRepository({this.responder});

  /// Answers a request synchronously. Defaults to an empty page.
  Result<RemoteSessionHistoryPage> Function(RemoteSessionHistoryRequest)?
  responder;

  /// When `true`, every request waits in [pending] until completed.
  bool holdRequests = false;

  final List<RemoteSessionHistoryRequest> requests = [];
  final List<
    ({
      RemoteSessionHistoryRequest request,
      Completer<Result<RemoteSessionHistoryPage>> completer,
    })
  >
  pending = [];

  @override
  Future<Result<RemoteSessionHistoryPage>> load(
    RemoteSessionHistoryRequest request,
  ) {
    requests.add(request);
    if (holdRequests) {
      final completer = Completer<Result<RemoteSessionHistoryPage>>();
      pending.add((request: request, completer: completer));
      return completer.future;
    }
    final answer = responder?.call(request) ?? Success(emptyPage(request));
    return Future.value(answer);
  }

  /// Completes the [index]-th held request.
  void complete(int index, Result<RemoteSessionHistoryPage> result) =>
      pending[index].completer.complete(result);
}

RemoteSessionHistoryPage emptyPage(RemoteSessionHistoryRequest request) =>
    RemoteSessionHistoryPage(
      items: const [],
      page: request.page,
      limit: request.limit,
      total: 0,
      totalPages: 0,
    );

const String historyDeviceId = '550e8400-e29b-41d4-a716-446655440000';
const String historyTechnicianId = '11111111-2222-3333-4444-555555555555';
const String otherHistoryTechnicianId = '7c9e6679-7425-40de-944b-e07fc1f90ae7';

RemoteSessionHistoryEntry buildHistoryEntry({
  String id = '3d1b9e64-9a0f-4c88-9d0a-6f2a5c7e8b10',
  String supportRequestId = '8f14e45f-ceea-4d3c-b4e2-2f4b3c9a1d77',
  RemoteSessionStatus status = RemoteSessionStatus.closed,
  DateTime? createdAt,
  DateTime? connectedAt,
  DateTime? endedAt,
  RemoteSessionEndedBy? endedBy = RemoteSessionEndedBy.technician,
  int? activeDurationSeconds = 900,
  bool connected = true,
  String deviceId = historyDeviceId,
  String publicId = '384-729-142',
  String? deviceName = 'Tablet Tolva 01',
  String? deviceAlias,
  String technicianId = historyTechnicianId,
  String technicianName = 'Ana Torres',
}) {
  final created = createdAt ?? DateTime.utc(2026, 12, 9, 10);
  return RemoteSessionHistoryEntry(
    id: id,
    supportRequestId: supportRequestId,
    status: status,
    createdAt: created,
    connectedAt: connected
        ? (connectedAt ?? created.add(const Duration(minutes: 1)))
        : null,
    endedAt: status == RemoteSessionStatus.closed
        ? (endedAt ?? created.add(const Duration(minutes: 16)))
        : null,
    endedBy: status == RemoteSessionStatus.closed ? endedBy : null,
    activeDurationSeconds: activeDurationSeconds,
    device: RemoteSessionHistoryDevice(
      id: deviceId,
      publicId: publicId,
      name: deviceName,
      alias: deviceAlias,
    ),
    technician: RemoteSessionHistoryTechnician(
      id: technicianId,
      name: technicianName,
    ),
  );
}

/// [count] closed assistances, newest first, one hour apart.
List<RemoteSessionHistoryEntry> buildHistoryEntries(
  int count, {
  int offset = 0,
  String technicianId = historyTechnicianId,
  String technicianName = 'Ana Torres',
}) => [
  for (var i = offset; i < offset + count; i++)
    buildHistoryEntry(
      id: '00000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
      supportRequestId:
          '10000000-0000-4000-8000-${i.toString().padLeft(12, '0')}',
      createdAt: DateTime.utc(2026, 12, 9, 10).subtract(Duration(hours: i)),
      publicId: '384-729-${i.toString().padLeft(3, '0')}',
      deviceName: 'Tablet $i',
      technicianId: technicianId,
      technicianName: technicianName,
    ),
];

RemoteSessionHistoryPage buildHistoryPage(
  List<RemoteSessionHistoryEntry> items, {
  int page = 1,
  int limit = 20,
  int? total,
}) {
  final resolvedTotal = total ?? items.length;
  return RemoteSessionHistoryPage(
    items: items,
    page: page,
    limit: limit,
    total: resolvedTotal,
    totalPages: (resolvedTotal / limit).ceil(),
  );
}

/// A fixed UTC offset, standing in for the browser's time zone.
class FixedOffsetLocalCalendar implements LocalCalendar {
  const FixedOffsetLocalCalendar(this.offset);

  final Duration offset;

  @override
  ZonedInstant startOfDay(CalendarDay day) => ZonedInstant(
    DateTime.utc(day.year, day.month, day.day).subtract(offset),
    offset,
  );

  @override
  DateTime wallClock(DateTime instant) => instant.toUtc().add(offset);

  @override
  Duration offsetAt(DateTime instant) => offset;
}

/// A zone that changes offset at [changeAt] (an instant): [before] until
/// then, [after] from then on — a daylight saving change.
class SwitchingOffsetLocalCalendar implements LocalCalendar {
  const SwitchingOffsetLocalCalendar({
    required this.changeAt,
    required this.before,
    required this.after,
  });

  final DateTime changeAt;
  final Duration before;
  final Duration after;

  @override
  Duration offsetAt(DateTime instant) =>
      instant.toUtc().isBefore(changeAt) ? before : after;

  @override
  ZonedInstant startOfDay(CalendarDay day) {
    final midnight = DateTime.utc(day.year, day.month, day.day);
    // Try the offset in force after the change first; fall back to before.
    final candidate = midnight.subtract(after);
    final offset = offsetAt(candidate) == after ? after : before;
    return ZonedInstant(midnight.subtract(offset), offset);
  }

  @override
  DateTime wallClock(DateTime instant) =>
      instant.toUtc().add(offsetAt(instant));
}

const Failure historyTimeout = TimeoutFailure();
