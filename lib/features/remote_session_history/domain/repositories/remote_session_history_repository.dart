import '../../../../core/error/result.dart';
import '../entities/remote_session_history_page.dart';
import '../entities/remote_session_history_request.dart';

/// Read access to the history of remote assistances.
///
/// The scope — own sessions for a `tecnico`, everyone's for an `admin` — is
/// decided by the backend from the User JWT. Nothing here widens it.
abstract interface class RemoteSessionHistoryRepository {
  /// `GET /remote-sessions/history`.
  Future<Result<RemoteSessionHistoryPage>> load(
    RemoteSessionHistoryRequest request,
  );
}
