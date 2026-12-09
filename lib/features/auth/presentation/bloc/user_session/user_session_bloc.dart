import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/error/failure.dart';
import '../../../../../core/error/result.dart';
import '../../../../../core/logging/debug_log.dart';
import '../../../domain/entities/authenticated_user.dart';
import '../../../domain/entities/user_session.dart';
import '../../../domain/usecases/log_in.dart'
    show kTechnicianConsoleAccessDeniedMessage;
import '../../../domain/usecases/log_out.dart';
import '../../../domain/usecases/restore_session.dart';
import '../../../domain/usecases/verify_session.dart';

part 'user_session_event.dart';
part 'user_session_state.dart';

/// Shown on the login page after the session stopped being accepted.
const String kSessionExpiredNotice =
    'Tu sesión expiró o dejó de ser válida. Inicia sesión nuevamente.';

/// Global authentication coordinator.
///
/// It decides what the application shows: startup check, login, connection
/// error or the authenticated console. It never touches the token storage
/// directly; the use cases and the repository do.
class UserSessionBloc extends Bloc<UserSessionEvent, UserSessionState> {
  UserSessionBloc({
    required RestoreSession restoreSession,
    required LogOut logOut,
    required VerifySession verifySession,
  }) : _restoreSession = restoreSession,
       _logOut = logOut,
       _verifySession = verifySession,
       super(const UserSessionCheckingStoredSession()) {
    on<UserSessionStarted>(_onStarted);
    on<UserSessionRetryRequested>(_onRetryRequested);
    on<UserSessionSignedIn>(_onSignedIn);
    on<UserSessionInvalidated>(_onInvalidated);
    on<UserSessionSignOutRequested>(_onSignOutRequested);
    on<UserSessionVerificationRequested>(_onVerificationRequested);
  }

  final RestoreSession _restoreSession;
  final LogOut _logOut;
  final VerifySession _verifySession;

  /// Bumped whenever the session changes hands — signed in, signed out,
  /// invalidated — so a verification answered afterwards is about a session
  /// that is gone, and is dropped.
  int _epoch = 0;

  /// The session a `GET /auth/check-status` is in flight for. One at a time
  /// per session: a burst of doubts costs one request, and its answer settles
  /// all of them.
  int? _verifyingEpoch;

  Future<void> _onStarted(
    UserSessionStarted event,
    Emitter<UserSessionState> emit,
  ) async {
    emit(const UserSessionCheckingStoredSession());
    await _restore(emit);
  }

  Future<void> _onRetryRequested(
    UserSessionRetryRequested event,
    Emitter<UserSessionState> emit,
  ) async {
    emit(const UserSessionAuthenticating());
    await _restore(emit);
  }

  void _onSignedIn(UserSessionSignedIn event, Emitter<UserSessionState> emit) {
    _epoch++;
    emit(UserSessionAuthenticated(event.session));
  }

  /// The console has a reason to doubt the session — the server closed its
  /// `/technicians` socket — and asks the backend, once.
  ///
  /// Only a definitive answer ends the session: `401`, or an account that may
  /// no longer use the console. A network failure, a timeout, a `5xx` or a
  /// `403` decide nothing, and the session is kept exactly as it was — the
  /// next handshake of the socket is the other authoritative answer.
  Future<void> _onVerificationRequested(
    UserSessionVerificationRequested event,
    Emitter<UserSessionState> emit,
  ) async {
    if (state is! UserSessionAuthenticated) return;
    final epoch = _epoch;
    if (_verifyingEpoch == epoch) return;
    _verifyingEpoch = epoch;
    try {
      final outcome = await _verifySession();
      if (isClosed || epoch != _epoch) return;
      if (state is! UserSessionAuthenticated) return;
      switch (outcome) {
        case SessionStillValid():
          // The renewed token is already stored; the session on screen is the
          // same one, so nothing is emitted and nothing restarts.
          logDebug('user session confirmed by check-status');
        case SessionUnverified():
          logDebug('user session could not be verified: ${outcome.failure}');
        case SessionRevoked(:final reason):
          logDebug('user session revoked (${reason.name})');
          _epoch++;
          emit(
            UserSessionUnauthenticated(
              notice: reason == SessionRevocationReason.accessWithdrawn
                  ? kTechnicianConsoleAccessDeniedMessage
                  : event.noticeIfRevoked,
            ),
          );
      }
    } finally {
      if (_verifyingEpoch == epoch) _verifyingEpoch = null;
    }
  }

  Future<void> _onInvalidated(
    UserSessionInvalidated event,
    Emitter<UserSessionState> emit,
  ) async {
    // Already signed out: a second 401 arriving from another in-flight request
    // must not overwrite the reason the user is already reading.
    if (state is UserSessionUnauthenticated) return;
    _epoch++;
    await _logOut();
    // Another invalidation may have finished while the token was dropped:
    // the first reason given is the one the user reads.
    if (state is UserSessionUnauthenticated) return;
    emit(UserSessionUnauthenticated(notice: event.notice));
  }

  Future<void> _onSignOutRequested(
    UserSessionSignOutRequested event,
    Emitter<UserSessionState> emit,
  ) async {
    // There is no server side logout in the backend contract: the session ends
    // by dropping the User JWT locally.
    _epoch++;
    await _logOut();
    emit(const UserSessionUnauthenticated());
  }

  Future<void> _restore(Emitter<UserSessionState> emit) async {
    final result = await _restoreSession();

    switch (result) {
      case Success<SessionRestoreOutcome>(:final value):
        switch (value) {
          case NoStoredSession():
            emit(const UserSessionUnauthenticated());
          case RestoredSession(:final session):
            emit(UserSessionAuthenticated(session));
        }
      case Failed<SessionRestoreOutcome>(:final failure):
        emit(_stateForFailure(failure));
    }
  }

  UserSessionState _stateForFailure(Failure failure) => switch (failure) {
    // The backend is unreachable or broken: the stored token is still kept, so
    // the user only has to retry.
    NetworkFailure() => UserSessionConnectionError(message: failure.message),
    ServerFailure() => UserSessionConnectionError(message: failure.message),
    UnexpectedFailure() => UserSessionConnectionError(message: failure.message),
    // The token was rejected and has already been cleared by the repository.
    AuthFailure() => const UserSessionUnauthenticated(),
    // Valid account, but not allowed in this console.
    ForbiddenFailure() => UserSessionUnauthenticated(notice: failure.message),
    _ => UserSessionUnauthenticated(notice: failure.message),
  };
}
