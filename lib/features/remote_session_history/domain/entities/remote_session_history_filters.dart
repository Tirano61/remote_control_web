import 'package:equatable/equatable.dart';

import '../../../remote_session/domain/entities/remote_session_status.dart';
import '../time/local_calendar.dart';
import 'remote_session_history_entry.dart';

/// A device chosen as a filter.
///
/// Only [id] — the internal UUID — reaches the backend. [publicId] and [name]
/// are kept so the chip can say which tablet it is.
class HistoryDeviceFilter extends Equatable {
  const HistoryDeviceFilter({
    required this.id,
    required this.publicId,
    this.name,
  });

  factory HistoryDeviceFilter.fromEntry(RemoteSessionHistoryDevice device) =>
      HistoryDeviceFilter(
        id: device.id,
        publicId: device.publicId,
        name: device.name,
      );

  final String id;
  final String publicId;
  final String? name;

  String get label {
    final value = name?.trim();
    return (value == null || value.isEmpty) ? publicId : '$value · $publicId';
  }

  @override
  List<Object?> get props => [id, publicId, name];
}

/// A technician chosen as a filter. Only [id] reaches the backend.
class HistoryTechnicianFilter extends Equatable {
  const HistoryTechnicianFilter({required this.id, required this.name});

  factory HistoryTechnicianFilter.fromEntry(
    RemoteSessionHistoryTechnician technician,
  ) => HistoryTechnicianFilter(id: technician.id, name: technician.displayName);

  final String id;
  final String name;

  @override
  List<Object?> get props => [id, name];
}

/// What the technician chose to look at.
///
/// Everything here is applied by the backend. Nothing narrows a page that was
/// already received, which would look like a filter over the whole history
/// while only filtering 20 rows.
class RemoteSessionHistoryFilters extends Equatable {
  const RemoteSessionHistoryFilters({
    this.status = defaultStatus,
    this.device,
    this.technician,
    this.fromDay,
    this.toDay,
  });

  /// The backend's own default: the history is of closed sessions.
  static const RemoteSessionStatus defaultStatus = RemoteSessionStatus.closed;

  /// One status per request, as the contract decides. `CONNECTING` and
  /// `ACTIVE` are kept apart: they are different states.
  static const List<RemoteSessionStatus> selectableStatuses = [
    RemoteSessionStatus.closed,
    RemoteSessionStatus.active,
    RemoteSessionStatus.connecting,
  ];

  final RemoteSessionStatus status;
  final HistoryDeviceFilter? device;

  /// Only ever sent for an `admin`. A `tecnico` already sees only their own
  /// sessions, decided by the backend from the token.
  final HistoryTechnicianFilter? technician;

  /// First day included, in the local calendar.
  final CalendarDay? fromDay;

  /// Last day included, in the local calendar. The request sends the start of
  /// the *following* day, because the backend's upper bound is exclusive.
  final CalendarDay? toDay;

  /// Nothing but the default listing.
  bool get isDefault =>
      status == defaultStatus &&
      device == null &&
      technician == null &&
      fromDay == null &&
      toDay == null;

  bool get hasDateRange => fromDay != null || toDay != null;

  /// Why these filters cannot be sent, or `null` when they can.
  ///
  /// Checked before any request: the backend would answer `400`, and a page of
  /// results for filters that make no sense would only mislead.
  String? get validationMessage {
    final from = fromDay;
    final to = toDay;
    if (from != null && to != null && to.isBefore(from)) {
      return 'La fecha «Hasta» no puede ser anterior a «Desde».';
    }
    return null;
  }

  bool get isValid => validationMessage == null;

  /// The half-open interval `[dateFrom, dateTo)` the backend applies to
  /// `createdAt`.
  ///
  /// `dateFrom` is the local midnight that starts [fromDay]; `dateTo` the
  /// local midnight that starts the day *after* [toDay], so the whole last day
  /// is included and nothing of the next one.
  ({ZonedInstant? dateFrom, ZonedInstant? dateTo}) instantRange(
    LocalCalendar calendar,
  ) => (
    dateFrom: fromDay == null ? null : calendar.startOfDay(fromDay!),
    dateTo: toDay == null ? null : calendar.startOfDay(toDay!.next()),
  );

  RemoteSessionHistoryFilters copyWith({
    RemoteSessionStatus? status,
    HistoryDeviceFilter? Function()? device,
    HistoryTechnicianFilter? Function()? technician,
    CalendarDay? Function()? fromDay,
    CalendarDay? Function()? toDay,
  }) => RemoteSessionHistoryFilters(
    status: status ?? this.status,
    device: device == null ? this.device : device(),
    technician: technician == null ? this.technician : technician(),
    fromDay: fromDay == null ? this.fromDay : fromDay(),
    toDay: toDay == null ? this.toDay : toDay(),
  );

  @override
  List<Object?> get props => [status, device, technician, fromDay, toDay];
}
