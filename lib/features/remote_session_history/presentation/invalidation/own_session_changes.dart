import '../../../remote_session/presentation/bloc/remote_session/remote_session_bloc.dart';

/// Follows the technician's own session through [RemoteSessionBloc]'s states
/// and says when it changed in a way the history can show: a session created,
/// activated or closed — whoever closed it (this console, the tablet, the
/// backend after `remote-session:closed`).
///
/// It only reads settled states. Loading, a failed read and a close still
/// being confirmed say nothing new, so they neither trigger a reload nor
/// reset what is known. A repeated state is not a change, so a duplicated
/// realtime notice that leads to the same state reloads nothing.
class OwnSessionChangeTracker {
  /// `id:STATUS` of the live session, `null` for none.
  String? _signature;

  /// Whether [state] changed the technician's own session.
  bool observe(RemoteSessionState state) {
    final String? next;
    switch (state) {
      case RemoteSessionLive(:final session):
        next = '${session.id}:${session.status.wireValue}';
      case RemoteSessionIdle():
        next = null;
      default:
        return false;
    }
    if (next == _signature) return false;
    _signature = next;
    return true;
  }
}

/// One event per change of the technician's own session.
///
/// [initial] is the state the listener starts from — the current state of the
/// BLoC when a history is created after the console already knew its session.
/// Without it, the first settled state would always look like a change, and a
/// history opened during an assistance would read itself twice.
Stream<Object?> ownSessionChanges(
  Stream<RemoteSessionState> states, {
  RemoteSessionState? initial,
}) {
  final tracker = OwnSessionChangeTracker();
  if (initial != null) tracker.observe(initial);
  return states.where(tracker.observe);
}
