import 'package:equatable/equatable.dart';

import '../../../remote_session/domain/entities/remote_session_status.dart';
import '../time/local_calendar.dart';

/// Exactly what one `GET /remote-sessions/history` asks for.
///
/// Built from the filters on screen, already validated: ids are UUIDs taken
/// from backend data, dates are instants with their offset.
class RemoteSessionHistoryRequest extends Equatable {
  const RemoteSessionHistoryRequest({
    required this.page,
    required this.limit,
    required this.status,
    this.deviceId,
    this.technicianId,
    this.dateFrom,
    this.dateTo,
  });

  /// Bounds of the contract.
  static const int minPage = 1;
  static const int maxPage = 10000;
  static const int defaultLimit = 20;

  /// Page sizes offered on screen, all within the contract's 1–100.
  static const List<int> pageSizes = [20, 50, 100];

  final int page;
  final int limit;
  final RemoteSessionStatus status;
  final String? deviceId;
  final String? technicianId;
  final ZonedInstant? dateFrom;
  final ZonedInstant? dateTo;

  @override
  List<Object?> get props => [
    page,
    limit,
    status,
    deviceId,
    technicianId,
    dateFrom,
    dateTo,
  ];

  @override
  String toString() =>
      'RemoteSessionHistoryRequest(page: $page, limit: $limit, '
      'status: ${status.wireValue}, deviceId: $deviceId, '
      'technicianId: $technicianId, dateFrom: $dateFrom, dateTo: $dateTo)';
}
