import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show setEquals;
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

/// Shown on the login page after another tab signed out.
const String kSignedOutInAnotherTabNotice =
    'La sesión se cerró en otra pestaña de este navegador.';

/// Shown on the login page after another tab signed in with another account.
const String kReplacedInAnotherTabNotice =
    'En otra pestaña de este navegador se inició sesión con otra cuenta, así '
    'que esta se cerró. Para usar dos cuentas a la vez, abre cada una en un '
    'perfil de navegador distinto.';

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
    on<UserSessionStoreChanged>(_onStoreChanged);
    on<UserSessionPasswordChanged>(_onPasswordChanged);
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

  /// The last session that ended because the backend refused its token, while
  /// no other has been signed in since. Its explanation can still be made more
  /// precise by whoever caused the refusal.
  UserSession? _refusedSession;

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

  @override
  void onChange(Change<UserSessionState> change) {
    super.onChange(change);
    // A session on screen again: the refused one is no longer the last.
    if (change.nextState is UserSessionAuthenticated) _refusedSession = null;
  }

  /// The console has a reason to doubt the session — the server closed its
  /// `/technicians` socket, or refused an administrative request — and asks the
  /// backend, once.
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
        case SessionStillValid(:final session):
          // The renewed token is already stored; the session on screen is the
          // same one, so nothing is emitted and nothing restarts — unless the
          // account holds other roles now, and the console must show others.
          logDebug('user session confirmed by check-status');
          final shown = (state as UserSessionAuthenticated).user;
          if (!setEquals(shown.roles.toSet(), session.user.roles.toSet())) {
            emit(UserSessionAuthenticated(session));
          }
        case SessionUnverified():
          logDebug('user session could not be verified: ${outcome.failure}');
        case SessionRevoked(:final reason):
          logDebug('user session revoked (${reason.name})');
          _epoch++;
          if (reason == SessionRevocationReason.tokenRejected) {
            _refusedSession = (state as UserSessionAuthenticated).session;
          }
          emit(
            UserSessionUnauthenticated(
              notice: _notice(reason, event.noticeIfRevoked, event.detail),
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
    final shown = state;
    _epoch++;
    // A request that found no token of this user to send looks like a rejected
    // one: what another tab did is the better explanation.
    final lost = await _verifySession.lostToAnotherTab();
    await _logOut.afterRejection();
    // Another invalidation may have finished while the token was dropped:
    // the first reason given is the one the user reads.
    if (state is UserSessionUnauthenticated) return;
    if (lost == null && shown is UserSessionAuthenticated) {
      _refusedSession = shown.session;
    }
    emit(
      UserSessionUnauthenticated(
        notice: _notice(lost, event.notice, event.detail),
      ),
    );
  }

  /// The browser profile holds one session, and another tab just changed it.
  ///
  /// Signed in as somebody else, or signed out: this tab stops showing what
  /// belonged to its user, at once and without asking the backend. It does not
  /// take the new session over either — with it would come that user's
  /// assistance, which is open in the other tab. The login page says what
  /// happened, and the new token is left alone.
  Future<void> _onStoreChanged(
    UserSessionStoreChanged event,
    Emitter<UserSessionState> emit,
  ) async {
    if (state is! UserSessionAuthenticated) return;
    final epoch = _epoch;
    final lost = await _verifySession.lostToAnotherTab();
    if (isClosed || epoch != _epoch || lost == null) return;
    logDebug('user session lost to another tab (${lost.name})');
    _epoch++;
    await _logOut();
    if (state is! UserSessionAuthenticated) return;
    emit(
      UserSessionUnauthenticated(
        notice: _notice(lost, kSessionExpiredNotice, event.detail),
      ),
    );
  }

  /// The user changed their own password, and the backend says it revoked the
  /// session that asked: see [UserSessionPasswordChanged].
  Future<void> _onPasswordChanged(
    UserSessionPasswordChanged event,
    Emitter<UserSessionState> emit,
  ) async {
    final current = state;
    if (current is UserSessionUnauthenticated) {
      // The closed socket got there first, and the session already ended for
      // the same reason: only its explanation is now known.
      if (_refusedSession == event.session) {
        _refusedSession = null;
        emit(UserSessionUnauthenticated(notice: event.notice));
      }
      return;
    }
    if (current is! UserSessionAuthenticated ||
        current.session != event.session) {
      return;
    }
    logDebug('user session revoked by a change of its own password');
    _epoch++;
    // The token that sent the change was reported as refused: that one goes,
    // and a newer login of another tab stays.
    await _logOut.afterRejection();
    // Another way of ending it may have finished meanwhile; this one says why.
    if (state is UserSessionAuthenticated && state != current) return;
    emit(UserSessionUnauthenticated(notice: event.notice));
  }

  static String _notice(
    SessionRevocationReason? reason,
    String otherwise,
    String? detail,
  ) {
    final notice = switch (reason) {
      SessionRevocationReason.accessWithdrawn =>
        kTechnicianConsoleAccessDeniedMessage,
      SessionRevocationReason.noStoredToken => kSignedOutInAnotherTabNotice,
      SessionRevocationReason.replacedByAnotherUser =>
        kReplacedInAnotherTabNotice,
      SessionRevocationReason.tokenRejected || null => otherwise,
    };
    return detail == null ? notice : '$notice $detail';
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
