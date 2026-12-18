import '../../../../core/pagination/paged_result.dart';
import 'remote_session_history_entry.dart';

/// One page of `GET /remote-sessions/history`: `createdAt` descending then `id`
/// descending, kept as received.
class RemoteSessionHistoryPage extends PagedResult<RemoteSessionHistoryEntry> {
  const RemoteSessionHistoryPage({
    required super.items,
    required super.page,
    required super.limit,
    required super.total,
    required super.totalPages,
  });
}
