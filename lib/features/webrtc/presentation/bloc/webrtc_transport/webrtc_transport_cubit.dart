import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/logging/debug_log.dart';
import '../../../domain/entities/webrtc_transport_sample.dart';
import '../webrtc_session/webrtc_session_bloc.dart';

part 'webrtc_transport_state.dart';

/// Says how the connection of one assistance travels, while somebody looks.
///
/// The browser has no event for most of this, so it has to be asked, and that
/// is done only when all of it holds:
///
/// ```text
/// the diagnosis is on screen ([watch])
/// + the peer connection of this very session is connected
/// ```
///
/// One question at a time, [defaultInterval] apart: the next one is planned when
/// the previous was answered, so a slow browser is never asked twice. Closing
/// the panel, losing the connection or replacing it stops it, and what it said
/// goes with it: nothing of one peer connection is shown about another.
///
/// Information only. Nothing reads it to decide anything.
class WebRtcTransportCubit extends Cubit<WebRtcTransportState> {
  WebRtcTransportCubit({
    required String remoteSessionId,
    required WebRtcSessionBloc webRtcSessionBloc,
    Duration interval = defaultInterval,
  }) : _remoteSessionId = remoteSessionId,
       _webRtcSessionBloc = webRtcSessionBloc,
       _interval = interval,
       super(WebRtcTransportState.unavailable) {
    _subscription = webRtcSessionBloc.stream.listen((_) => _update());
  }

  static const Duration defaultInterval = Duration(seconds: 2);

  final String _remoteSessionId;
  final WebRtcSessionBloc _webRtcSessionBloc;
  final Duration _interval;
  late final StreamSubscription<WebRtcSessionState> _subscription;

  bool _isWatched = false;

  /// Names the current run of samples. An answer of a previous one is dropped.
  int _run = 0;
  bool _isRunning = false;
  Timer? _timer;

  /// The sample before, of the same peer connection: what a rate is measured
  /// from. Gone with [_stop], which every change of peer connection goes
  /// through.
  WebRtcTransportSample? _previous;

  /// What was last said in the log, to say it once.
  String? _logged;

  @visibleForTesting
  bool get isSampling => _isRunning;

  /// Whether somebody can see the diagnosis right now.
  void watch({required bool isVisible}) {
    if (_isWatched == isVisible || isClosed) return;
    _isWatched = isVisible;
    _update();
  }

  void _update() {
    if (isClosed) return;
    final session = _webRtcSessionBloc.state;
    final isDue =
        _isWatched &&
        session.isConnected &&
        session.remoteSessionId == _remoteSessionId;
    if (isDue == _isRunning) return;
    if (isDue) {
      _isRunning = true;
      unawaited(_sample(++_run));
      return;
    }
    _stop();
    emit(WebRtcTransportState.unavailable);
  }

  Future<void> _sample(int run) async {
    final sample = await _webRtcSessionBloc.readTransport(_remoteSessionId);
    if (isClosed || run != _run) return;
    emit(_stateOf(sample));
    _log(sample);
    _previous = sample;
    _timer = Timer(_interval, () => unawaited(_sample(run)));
  }

  void _stop() {
    _run++;
    _isRunning = false;
    _timer?.cancel();
    _timer = null;
    _previous = null;
  }

  WebRtcTransportState _stateOf(WebRtcTransportSample? sample) {
    if (sample == null) return WebRtcTransportState.unavailable;
    return WebRtcTransportState(
      route: sample.route,
      protocol: sample.protocol,
      roundTripTime: sample.roundTripTime,
      bitsPerSecond: _bitsPerSecond(sample),
      packetLoss: _packetLoss(sample),
    );
  }

  /// Between two samples of the same pair, and nothing otherwise: the count of
  /// another one starts from zero.
  int? _bitsPerSecond(WebRtcTransportSample sample) {
    final previous = _previous;
    if (previous == null || previous.pairId != sample.pairId) return null;
    final before = previous.bytesReceived;
    final now = sample.bytesReceived;
    final elapsed = sample.takenAt - previous.takenAt;
    if (before == null || now == null || now < before) return null;
    if (elapsed <= Duration.zero) return null;
    return ((now - before) * 8 * Duration.microsecondsPerSecond) ~/
        elapsed.inMicroseconds;
  }

  /// Of every packet of video the tablet sent on this connection, the part that
  /// did not arrive.
  static double? _packetLoss(WebRtcTransportSample sample) {
    final received = sample.packetsReceived;
    final lost = sample.packetsLost;
    if (received == null || lost == null) return null;
    // Duplicates may leave the count below zero (RFC 3550): nothing is missing.
    final missing = lost < 0 ? 0 : lost;
    final expected = received + missing;
    return expected <= 0 ? null : missing / expected;
  }

  void _log(WebRtcTransportSample? sample) {
    final what = sample == null
        ? 'not available'
        : '${sample.route?.name ?? 'unknown'}/'
              '${sample.protocol?.name ?? 'unknown'}';
    if (what == _logged) return;
    _logged = what;
    // No address and no server: which way, and over what.
    logDebug('webrtc transport $what $_remoteSessionId');
  }

  @override
  Future<void> close() async {
    _stop();
    await _subscription.cancel();
    return super.close();
  }
}
