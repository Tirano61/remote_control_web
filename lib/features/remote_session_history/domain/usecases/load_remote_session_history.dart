import '../../../../core/error/result.dart';
import '../entities/remote_session_history_page.dart';
import '../entities/remote_session_history_request.dart';
import '../repositories/remote_session_history_repository.dart';

/// Reads one page of the history of remote assistances.
class LoadRemoteSessionHistory {
  const LoadRemoteSessionHistory({
    required RemoteSessionHistoryRepository repository,
  }) : _repository = repository;

  final RemoteSessionHistoryRepository _repository;

  Future<Result<RemoteSessionHistoryPage>> call(
    RemoteSessionHistoryRequest request,
  ) => _repository.load(request);
}
