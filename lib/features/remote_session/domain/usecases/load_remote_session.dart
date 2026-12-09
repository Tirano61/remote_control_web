import '../../../../core/error/result.dart';
import '../entities/remote_session.dart';
import '../repositories/remote_session_repository.dart';

/// `GET /remote-sessions/:id` — one session of the authenticated technician,
/// closed ones included.
///
/// Used to tell the technician how an assistance that just ended was closed:
/// `endedBy` and `endedAt` as the backend recorded them. It never brings a
/// session back: what it answers is only shown, and only about a session the
/// console already knows is over.
class LoadRemoteSession {
  const LoadRemoteSession({required RemoteSessionRepository repository})
    : _repository = repository;

  final RemoteSessionRepository _repository;

  Future<Result<RemoteSession>> call({required String remoteSessionId}) =>
      _repository.load(id: remoteSessionId);
}
