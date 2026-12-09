import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';
import 'package:remote_control_web/features/remote_session/presentation/bloc/remote_session/remote_session_bloc.dart';
import 'package:remote_control_web/features/remote_session_history/presentation/invalidation/own_session_changes.dart';

import '../../../support/remote_session_test_doubles.dart';

void main() {
  final connecting = RemoteSessionState.fromSession(buildRemoteSession());
  final active = RemoteSessionState.fromSession(
    buildRemoteSession(status: RemoteSessionStatus.active),
  );

  test('created, activated and closed are three changes', () {
    final tracker = OwnSessionChangeTracker();

    expect(tracker.observe(const RemoteSessionIdle()), isFalse);
    expect(tracker.observe(connecting), isTrue);
    expect(tracker.observe(active), isTrue);
    expect(tracker.observe(const RemoteSessionIdle()), isTrue);
  });

  test('a repeated state — a duplicated notice — is not a change', () {
    final tracker = OwnSessionChangeTracker()..observe(active);

    expect(tracker.observe(active), isFalse);
    expect(
      tracker.observe(
        RemoteSessionState.fromSession(
          buildRemoteSession(status: RemoteSessionStatus.active),
          isVerified: false,
        ),
      ),
      isFalse,
    );
  });

  test('loading, a failed read and a close being confirmed say nothing', () {
    final tracker = OwnSessionChangeTracker()..observe(active);

    expect(tracker.observe(const RemoteSessionLoading()), isFalse);
    expect(
      tracker.observe(const RemoteSessionFailure(NetworkFailure())),
      isFalse,
    );
    expect(
      tracker.observe(
        const RemoteSessionEnding(remoteSessionId: remoteSessionId),
      ),
      isFalse,
    );
    // The close is confirmed: now the history has a new row.
    expect(tracker.observe(const RemoteSessionIdle()), isTrue);
  });

  test('a different session is a change even with the same status', () {
    final tracker = OwnSessionChangeTracker()..observe(active);

    expect(
      tracker.observe(
        RemoteSessionState.fromSession(
          buildRemoteSession(id: 'another', status: RemoteSessionStatus.active),
        ),
      ),
      isTrue,
    );
  });

  test('as a stream: one event per change', () async {
    final states = StreamController<RemoteSessionState>();
    final events = <Object?>[];
    final subscription = ownSessionChanges(states.stream).listen(events.add);

    states
      ..add(const RemoteSessionIdle())
      ..add(active)
      ..add(active)
      ..add(const RemoteSessionLoading())
      ..add(const RemoteSessionIdle())
      ..add(const RemoteSessionIdle());
    await pumpEventQueue();

    expect(events, hasLength(2));
    await subscription.cancel();
    await states.close();
  });

  test('started from the current state: that state is not a change', () async {
    final states = StreamController<RemoteSessionState>();
    final events = <Object?>[];
    final subscription = ownSessionChanges(
      states.stream,
      initial: active,
    ).listen(events.add);

    // The same live session re-emitted (verified again, for example).
    states.add(active);
    await pumpEventQueue();
    expect(events, isEmpty);

    // Its close is.
    states.add(const RemoteSessionIdle());
    await pumpEventQueue();
    expect(events, hasLength(1));

    await subscription.cancel();
    await states.close();
  });
}
