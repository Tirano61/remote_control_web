import 'dart:async';

import '../../../../core/logging/debug_log.dart';
import '../../../../core/time/monotonic_clock.dart';
import '../entities/ice_configuration_answer.dart';
import '../entities/issued_ice_configuration.dart';
import '../entities/webrtc_ice_configuration.dart';
import '../repositories/ice_configuration_repository.dart';
import 'ice_configuration_source.dart';

/// Asks the backend for the ICE configuration of every negotiation, and decides
/// what to do when it cannot answer.
///
/// ```text
/// obtain
///   issued                          -> that one, and it is kept
///   refused (401 403 404 409 4xx)   -> denied; nothing is kept
///   anything else (no network, timeout, 5xx, 429, a malformed body)
///     one of this session is kept, with validity left -> that one
///     none                                            -> not obtained
/// ```
///
/// **One request per negotiation, and no retry here.** Recovering is the
/// console's job and it already has a schedule, which reads REST first: a
/// negotiation that got no configuration fails, and the next one asks again. A
/// second schedule in here would only compete with it.
///
/// **Asked every time.** The credentials of a recovery after an hour are new
/// whatever happened to the old ones. Nothing is renewed by a timer: a running
/// connection has no use for new credentials.
///
/// **Kept as a fallback only**, for a backend that cannot answer during a
/// recovery. Credentials are used again only for the session they were issued
/// for, while nothing withdrew its authority ([forget]), and with more than
/// [defaultReuseMargin] left. The same policy as `remote_control_device`.
///
/// **Never less than what the backend says.** With neither an answer nor a valid
/// one kept, no configuration is made up: connecting without TURN because the
/// backend was busy would fail silently on exactly the networks that need it.
///
/// One instance per signed-in console, in memory only. The log carries counts,
/// transports and validity — never a URL, a username or a credential.
final class RemoteSessionIceConfigurations implements IceConfigurationSource {
  RemoteSessionIceConfigurations({
    required IceConfigurationRepository repository,
    WebRtcIceConfiguration whenBackendHasNone = const WebRtcIceConfiguration(),
    Duration timeout = defaultTimeout,
    Duration reuseMargin = defaultReuseMargin,
    MonotonicClock clock = systemMonotonicClock,
    DateTime Function() wallClock = DateTime.now,
  }) : _repository = repository,
       _whenBackendHasNone = whenBackendHasNone,
       _timeout = timeout,
       _reuseMargin = reuseMargin,
       _clock = clock,
       _wallClock = wallClock;

  /// How long a negotiation waits for its configuration, whatever it is waiting
  /// for. A backend that answers does it in well under a second; this leaves
  /// room for a slow tunnel and for the few seconds a `429` asks for.
  static const Duration defaultTimeout = Duration(seconds: 8);

  /// The validity credentials must have left to be used again.
  ///
  /// The TURN server sees them when candidates are gathered, at once here; the
  /// margin is the tablet's (`remote_control_device` Prompt 49), so that both
  /// ends judge the same credentials alike, and it absorbs a backend and a TURN
  /// server whose clocks differ.
  static const Duration defaultReuseMargin = Duration(minutes: 2);

  /// A wait the backend cannot be asking for: its limit frees one request every
  /// 3 s. Keeps a wrong value from silencing the next negotiations.
  static const Duration _maxRetryAfter = Duration(seconds: 30);

  final IceConfigurationRepository _repository;

  /// Used when the backend answered that it has no server at all, and only
  /// then: see `AppConfig.webRtcStunUrl`.
  final WebRtcIceConfiguration _whenBackendHasNone;

  final Duration _timeout;
  final Duration _reuseMargin;
  final MonotonicClock _clock;
  final DateTime Function() _wallClock;

  _PendingRequest? _pending;
  _KeptConfiguration? _kept;

  /// No request leaves before this instant: the backend said so (`429`). It is
  /// the technician's limit, not a session's, so it outlives both.
  Duration _notBefore = Duration.zero;

  @override
  Future<IceConfigurationOutcome> obtain(String remoteSessionId) {
    abandon();
    // Issued for another session: never good for this one, and that one is over.
    if (_kept?.remoteSessionId != remoteSessionId) _kept = null;

    final pending = _PendingRequest(remoteSessionId);
    _pending = pending;
    unawaited(_run(pending));
    return pending.outcome;
  }

  @override
  void abandon() {
    final pending = _pending;
    if (pending == null) return;
    _pending = null;
    logDebug('ice configuration abandoned ${pending.remoteSessionId}');
    pending.abandon();
  }

  @override
  void forget() {
    abandon();
    _kept = null;
  }

  Future<void> _run(_PendingRequest pending) async {
    IceConfigurationOutcome outcome;
    try {
      outcome = await _resolve(pending);
    } catch (_) {
      // Not a path of this class; whatever it was, it is not a configuration,
      // and the negotiation must not be left waiting. Nothing is printed: an
      // exception here could quote the response.
      outcome = const IceConfigurationNotObtained();
    }
    if (pending.isAbandoned) return;
    if (identical(_pending, pending)) _pending = null;
    pending.complete(outcome);
  }

  Future<IceConfigurationOutcome> _resolve(_PendingRequest pending) async {
    final sessionId = pending.remoteSessionId;

    final wait = _notBefore - _clock();
    if (wait > Duration.zero) {
      // The backend already said no for now: what is kept is used before
      // waiting for anything.
      final kept = _usableKept();
      if (kept != null) return kept;
      if (wait >= _timeout) {
        logDebug('ice configuration not asked for, rate limited $sessionId');
        return const IceConfigurationNotObtained();
      }
      await pending.pause(wait);
      if (pending.isAbandoned) return const IceConfigurationAbandoned();
    }

    final askedAt = _now();
    final answer = await _ask(
      pending,
      wait > Duration.zero ? _timeout - wait : _timeout,
    );
    if (pending.isAbandoned) return const IceConfigurationAbandoned();

    switch (answer) {
      case IceConfigurationIssued(:final issued):
        return IceConfigurationReady(_keep(issued, askedAt));

      case IceConfigurationRefused(:final reason):
        _kept = null;
        logDebug('ice configuration refused (${reason.name}) $sessionId');
        return IceConfigurationDenied(reason);

      case IceConfigurationUnavailable(:final retryAfter):
        if (retryAfter != null) {
          _notBefore =
              _clock() +
              (retryAfter > _maxRetryAfter ? _maxRetryAfter : retryAfter);
        }
        logDebug(
          'ice configuration unavailable'
          '${retryAfter == null ? '' : ', retry after ${retryAfter.inSeconds} s'}'
          ' $sessionId',
        );

      case IceConfigurationMalformed():
        logDebug('ice configuration does not match the contract $sessionId');
    }
    return _usableKept() ?? const IceConfigurationNotObtained();
  }

  /// One request, for as long as it may take. What arrives after that is
  /// dropped, and the request cancelled.
  Future<IceConfigurationAnswer> _ask(
    _PendingRequest pending,
    Duration timeout,
  ) async {
    final overdue = pending.deadlineIn(timeout);
    try {
      return await Future.any([
        _repository.request(pending.remoteSessionId, abandoned: overdue),
        overdue.then((_) => const IceConfigurationUnavailable()),
      ]);
    } finally {
      pending.cancelDeadline();
    }
  }

  WebRtcIceConfiguration _keep(
    IssuedIceConfiguration issued,
    _Instant askedAt,
  ) {
    final fromBackend = issued.configuration;
    final configuration = fromBackend.iceServers.isEmpty
        ? _whenBackendHasNone
        : fromBackend;
    final ttl = issued.validity?.ttl;
    _kept = _KeptConfiguration(
      remoteSessionId: issued.remoteSessionId,
      configuration: configuration,
      // Counted from before the request left, so the time it took is never
      // counted as validity.
      issuedAt: askedAt,
      ttl: ttl,
    );
    logDebug(
      'ice configuration issued: ${configuration.summary}'
      '${ttl == null ? '' : ', valid for ${ttl.inSeconds} s'}'
      ' ${issued.remoteSessionId}',
    );
    return configuration;
  }

  /// What is kept, always of the session being asked for, if it is still good.
  IceConfigurationReady? _usableKept() {
    final kept = _kept;
    if (kept == null) return null;
    final ttl = kept.ttl;
    if (ttl != null && _ageOf(kept.issuedAt) + _reuseMargin >= ttl) {
      _kept = null;
      return null;
    }
    logDebug(
      'ice configuration used again, the one issued before is still valid '
      '${kept.remoteSessionId}',
    );
    return IceConfigurationReady(kept.configuration);
  }

  _Instant _now() => (monotonic: _clock(), wall: _wallClock());

  /// The longer of what the two clocks say has passed.
  ///
  /// The wall clock may be wrong or be moved, so it is never compared with
  /// `expiresAt`; the monotonic one may stand still while the computer sleeps,
  /// which depends on the browser and the system. Whichever is off, the mistake
  /// is to take the credentials for older than they are: then they are not used
  /// again, and the backend is asked.
  Duration _ageOf(_Instant instant) {
    final monotonic = _clock() - instant.monotonic;
    final wall = _wallClock().difference(instant.wall);
    return wall > monotonic ? wall : monotonic;
  }
}

typedef _Instant = ({Duration monotonic, DateTime wall});

/// A configuration issued earlier, with what decides whether it still counts.
final class _KeptConfiguration {
  const _KeptConfiguration({
    required this.remoteSessionId,
    required this.configuration,
    required this.issuedAt,
    required this.ttl,
  });

  final String remoteSessionId;
  final WebRtcIceConfiguration configuration;
  final _Instant issuedAt;

  /// `null`: nothing in it expires.
  final Duration? ttl;
}

/// One `obtain` being answered: its outcome, and the one timer it waits on.
final class _PendingRequest {
  _PendingRequest(this.remoteSessionId);

  final String remoteSessionId;

  final Completer<IceConfigurationOutcome> _outcome =
      Completer<IceConfigurationOutcome>();
  Completer<void>? _waiting;
  Timer? _timer;

  bool isAbandoned = false;

  Future<IceConfigurationOutcome> get outcome => _outcome.future;

  void complete(IceConfigurationOutcome outcome) {
    if (!_outcome.isCompleted) _outcome.complete(outcome);
  }

  /// Completes after [duration], or at once when this is abandoned.
  Future<void> pause(Duration duration) => deadlineIn(duration);

  Future<void> deadlineIn(Duration duration) {
    cancelDeadline();
    final waiting = Completer<void>();
    _waiting = waiting;
    _timer = Timer(duration, () {
      if (!waiting.isCompleted) waiting.complete();
    });
    return waiting.future;
  }

  void cancelDeadline() {
    _timer?.cancel();
    _timer = null;
    _waiting = null;
  }

  void abandon() {
    isAbandoned = true;
    final waiting = _waiting;
    cancelDeadline();
    if (waiting != null && !waiting.isCompleted) waiting.complete();
    complete(const IceConfigurationAbandoned());
  }
}
