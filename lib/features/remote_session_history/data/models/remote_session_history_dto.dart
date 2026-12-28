import '../../../../core/network/api_exception.dart';
import '../../../devices/data/models/device_alias_json.dart';
import '../../../remote_session/domain/entities/remote_session_ended_by.dart';
import '../../../remote_session/domain/entities/remote_session_status.dart';
import '../../domain/entities/remote_session_history_entry.dart';
import '../../domain/entities/remote_session_history_page.dart';

/// Maps the `GET /remote-sessions/history` response into domain entities.
///
/// Strict on what the contract says is always there, tolerant only where it
/// documents `null`: a row that cannot be trusted is not shown at all, since a
/// history that silently drops or invents fields is worse than an error.
class RemoteSessionHistoryDto {
  const RemoteSessionHistoryDto._();

  /// Throws [MalformedResponseApiException] when the shape is not the
  /// documented one.
  static RemoteSessionHistoryPage pageFromJson(Map<String, dynamic> json) {
    final items = json['items'];
    final page = _integer(json['page']);
    final limit = _integer(json['limit']);
    final total = _integer(json['total']);
    final totalPages = _integer(json['totalPages']);

    if (items is! List ||
        page == null ||
        limit == null ||
        total == null ||
        totalPages == null) {
      throw const MalformedResponseApiException();
    }

    return RemoteSessionHistoryPage(
      items: items.map(entryFromJson).toList(growable: false),
      page: page,
      limit: limit,
      total: total,
      totalPages: totalPages,
    );
  }

  static RemoteSessionHistoryEntry entryFromJson(dynamic value) {
    if (value is! Map) throw const MalformedResponseApiException();
    final id = value['id'];
    final supportRequestId = value['supportRequestId'];
    final status = value['status'];
    final createdAt = _date(value['createdAt']);

    if (id is! String ||
        supportRequestId is! String ||
        status is! String ||
        createdAt == null) {
      throw const MalformedResponseApiException();
    }

    return RemoteSessionHistoryEntry(
      id: id,
      supportRequestId: supportRequestId,
      status: RemoteSessionStatus.fromWire(status),
      createdAt: createdAt,
      connectedAt: _nullableDate(value['connectedAt']),
      endedAt: _nullableDate(value['endedAt']),
      endedBy: _endedBy(value['endedBy']),
      activeDurationSeconds: _nullableInteger(value['activeDurationSeconds']),
      device: _device(value['device']),
      technician: _technician(value['technician']),
    );
  }

  static RemoteSessionHistoryDevice _device(dynamic value) {
    if (value is! Map) throw const MalformedResponseApiException();
    final id = value['id'];
    final publicId = value['publicId'];
    final name = value['name'];
    final alias = value['alias'];
    if (id is! String ||
        publicId is! String ||
        (name != null && name is! String) ||
        (alias != null && alias is! String)) {
      throw const MalformedResponseApiException();
    }
    return RemoteSessionHistoryDevice(
      id: id,
      publicId: publicId,
      name: name as String?,
      alias: deviceAliasFromJson(alias),
    );
  }

  static RemoteSessionHistoryTechnician _technician(dynamic value) {
    if (value is! Map) throw const MalformedResponseApiException();
    final id = value['id'];
    final name = value['name'];
    if (id is! String || name is! String) {
      throw const MalformedResponseApiException();
    }
    return RemoteSessionHistoryTechnician(id: id, name: name);
  }

  static RemoteSessionEndedBy? _endedBy(dynamic value) {
    if (value == null) return null;
    if (value is! String) throw const MalformedResponseApiException();
    return RemoteSessionEndedBy.fromWire(value);
  }

  static int? _integer(dynamic value) {
    if (value is int) return value;
    if (value is double && value == value.truncateToDouble()) {
      return value.toInt();
    }
    return null;
  }

  static int? _nullableInteger(dynamic value) {
    if (value == null) return null;
    return _integer(value) ?? (throw const MalformedResponseApiException());
  }

  static DateTime? _date(dynamic value) =>
      value is String ? DateTime.tryParse(value) : null;

  static DateTime? _nullableDate(dynamic value) {
    if (value == null) return null;
    return _date(value) ?? (throw const MalformedResponseApiException());
  }
}
