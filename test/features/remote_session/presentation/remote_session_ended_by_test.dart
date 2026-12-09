import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_ended_by.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/activate_remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/close_remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/create_remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/load_current_remote_session.dart';
import 'package:remote_control_web/features/remote_session/domain/usecases/load_remote_session.dart';
import 'package:remote_control_web/features/remote_session/presentation/bloc/remote_session/remote_session_bloc.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/remote_session_test_doubles.dart';

Future<void> settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// WEB Prompt 28: an assistance closed by the backend (`SYSTEM`) — a
/// revocation, a grace period — is said to be over, by whom and when, and is
/// never presented as the technician's action nor as a connection that merely
/// dropped. Nothing of it ever comes back.
void main() {
  late FakeRemoteSessionRepository repository;
  late InMemoryPendingRemoteSessionCloseStore pendingCloses;
  late RemoteSessionBloc bloc;

  final systemEndedAt = DateTime.utc(2026, 3, 11, 9, 38, 5);

  setUp(() async {
    repository = FakeRemoteSessionRepository()
      ..current = buildRemoteSession(status: RemoteSessionStatus.active);
    pendingCloses = InMemoryPendingRemoteSessionCloseStore();
    bloc = RemoteSessionBloc(
      loadCurrentRemoteSession: LoadCurrentRemoteSession(
        repository: repository,
      ),
      createRemoteSession: CreateRemoteSession(repository: repository),
      activateRemoteSession: ActivateRemoteSession(repository: repository),
      closeRemoteSession: CloseRemoteSession(repository: repository),
      loadRemoteSession: LoadRemoteSession(repository: repository),
      pendingCloseStore: pendingCloses,
      closeRetryDelays: const [Duration(milliseconds: 5)],
    )..add(const RemoteSessionStarted());
    await settle();
    expect(bloc.state, isA<RemoteSessionActive>());
  });

  tearDown(() => bloc.close());

  /// The backend closes the session on its own, as a deactivation does.
  void closedBySystem() =>
      repository.closedElsewhere(RemoteSessionEndedBy.system);

  test('remote-session:closed SYSTEM: the server ended it, with its endedAt',
      () async {
    closedBySystem();

    bloc.add(
      const RemoteSessionClosedReported(remoteSessionId, endedBy: 'SYSTEM'),
    );
    await settle();

    expect(
      bloc.state,
      RemoteSessionIdle(
        notice: kRemoteSessionEndedBySystemNotice,
        endedBy: RemoteSessionEndedBy.system,
        endedAt: systemEndedAt,
      ),
    );
    expect(bloc.state.hasLiveSession, isFalse);
    expect(repository.loadedIds, [remoteSessionId]);
  });

  test('it is said at once, before any REST answer', () async {
    closedBySystem();
    final gate = Completer<void>();
    repository.currentGate = gate.future;

    bloc.add(
      const RemoteSessionClosedReported(remoteSessionId, endedBy: 'SYSTEM'),
    );
    await settle();

    final state = bloc.state as RemoteSessionIdle;
    expect(state.notice, kRemoteSessionEndedBySystemNotice);
    expect(state.endedBy, RemoteSessionEndedBy.system);
    gate.complete();
    await settle();
  });

  test('DEVICE is the tablet, never the technician', () async {
    repository.closedElsewhere(RemoteSessionEndedBy.device);

    bloc.add(
      const RemoteSessionClosedReported(remoteSessionId, endedBy: 'DEVICE'),
    );
    await settle();

    final state = bloc.state as RemoteSessionIdle;
    expect(state.notice, kRemoteSessionEndedByDeviceNotice);
    expect(state.endedBy, RemoteSessionEndedBy.device);
  });

  test('the event was lost: a read finds it over, and GET /:id says who',
      () async {
    closedBySystem();

    // The socket came back; the authority check reads REST.
    bloc.add(const RemoteSessionAuthorityCheckRequested(1));
    await settle();

    expect(
      bloc.state,
      RemoteSessionIdle(
        notice: kRemoteSessionEndedBySystemNotice,
        endedBy: RemoteSessionEndedBy.system,
        endedAt: systemEndedAt,
      ),
    );
  });

  test('the event was lost and GET /:id fails: still said to be over',
      () async {
    closedBySystem();
    repository.loadFailure = const NetworkFailure();

    bloc.add(const RemoteSessionRefreshRequested());
    await settle();

    expect(bloc.state, const RemoteSessionIdle(notice: kRemoteSessionEndedNotice));
  });

  test('a late read that still lists it never brings it back', () async {
    final gate = Completer<void>();
    repository.currentGate = gate.future;
    // This read left while the session was still ACTIVE.
    bloc.add(const RemoteSessionRefreshRequested());
    await settle();

    closedBySystem();
    bloc.add(
      const RemoteSessionClosedReported(remoteSessionId, endedBy: 'SYSTEM'),
    );
    await settle();
    repository.currentGate = null;
    gate.complete();
    await settle();

    expect(bloc.state, isA<RemoteSessionIdle>());
    expect(bloc.state.hasLiveSession, isFalse);
    expect(
      (bloc.state as RemoteSessionIdle).notice,
      kRemoteSessionEndedBySystemNotice,
    );
  });

  test('duplicated events change nothing more', () async {
    closedBySystem();
    bloc
      ..add(
        const RemoteSessionClosedReported(remoteSessionId, endedBy: 'SYSTEM'),
      )
      ..add(
        const RemoteSessionClosedReported(remoteSessionId, endedBy: 'SYSTEM'),
      );
    await settle();

    expect(
      (bloc.state as RemoteSessionIdle).endedBy,
      RemoteSessionEndedBy.system,
    );
    expect(repository.loadedIds, [remoteSessionId]);
  });

  test('FINALIZAR that the server had already closed stays the technician\'s '
      'own notice, with the backend endedBy beside it', () async {
    closedBySystem();

    bloc.add(const RemoteSessionCloseRequested());
    await settle();

    expect(
      bloc.state,
      RemoteSessionIdle(
        notice: kRemoteSessionFinishedNotice,
        endedBy: RemoteSessionEndedBy.system,
        endedAt: systemEndedAt,
      ),
    );
  });

  test('a SYSTEM close while FINALIZAR is pending never reopens it', () async {
    repository.closeFailure = const NetworkFailure();
    bloc.add(const RemoteSessionCloseRequested());
    await settle();
    expect(bloc.state, isA<RemoteSessionEnding>());

    // The deactivation closes it server side and the event arrives.
    closedBySystem();
    bloc.add(
      const RemoteSessionClosedReported(remoteSessionId, endedBy: 'SYSTEM'),
    );
    await settle();

    expect(bloc.state, isA<RemoteSessionIdle>());
    expect(bloc.state.hasLiveSession, isFalse);
    expect(pendingCloses.ids, isEmpty);
  });

  test('dismissed, nothing comes back from a late GET /:id', () async {
    closedBySystem();
    final gate = Completer<void>();
    repository.currentGate = gate.future;
    bloc.add(
      const RemoteSessionClosedReported(remoteSessionId, endedBy: 'SYSTEM'),
    );
    await settle();

    bloc.add(const RemoteSessionNoticeDismissed());
    await settle();
    repository.currentGate = null;
    gate.complete();
    await settle();

    expect(bloc.state, const RemoteSessionIdle());
  });

  test('signing out clears it', () async {
    closedBySystem();
    bloc.add(
      const RemoteSessionClosedReported(remoteSessionId, endedBy: 'SYSTEM'),
    );
    await settle();

    bloc.add(const RemoteSessionCleared());
    await settle();

    expect(bloc.state, const RemoteSessionInitial());
  });

  test('a new assistance forgets the previous end', () async {
    closedBySystem();
    bloc.add(
      const RemoteSessionClosedReported(remoteSessionId, endedBy: 'SYSTEM'),
    );
    await settle();

    repository.createResponse = buildRemoteSession(id: 'next-session-id');
    bloc.add(const RemoteSessionCreateRequested(requestId));
    await settle();

    expect(bloc.state, isA<RemoteSessionConnecting>());
    expect(bloc.state.session!.id, 'next-session-id');
  });
}
