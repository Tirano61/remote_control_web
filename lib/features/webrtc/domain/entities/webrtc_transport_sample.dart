import 'package:equatable/equatable.dart';

/// How the packets of an established connection travel.
enum WebRtcTransportRoute {
  /// Between this browser and the tablet, with no TURN server in between.
  direct,

  /// Through a TURN server, reserved by either end.
  relay,
}

/// What carries them out of this browser: to the tablet when the route is
/// direct, to the TURN server when this browser reserved the relay.
enum WebRtcTransportProtocol { udp, tcp, tls }

/// One reading of the connection as it is right now, from `getStats()`.
///
/// It is about the candidate pair ICE **selected**, never about the candidates
/// that were gathered: a `relay` candidate exists on every connection that has
/// a TURN server, and most of them never use it.
///
/// Every value the browser did not give is `null`. There is no address, no port
/// and no candidate here, and nothing decides on it: it is shown to the
/// technician and that is all.
final class WebRtcTransportSample extends Equatable {
  const WebRtcTransportSample({
    required this.pairId,
    required this.takenAt,
    this.route,
    this.protocol,
    this.roundTripTime,
    this.bytesReceived,
    this.packetsReceived,
    this.packetsLost,
  });

  /// Opaque name of the selected pair, only to tell whether two samples speak
  /// of the same one: the byte count starts from zero on another.
  final String pairId;

  /// `null` when the pair does not say: the browser reaches the tablet at an
  /// address that may be the tablet's own or that of a relay it reserved.
  final WebRtcTransportRoute? route;
  final WebRtcTransportProtocol? protocol;
  final Duration? roundTripTime;

  /// Everything received on the pair since it exists: video and control.
  final int? bytesReceived;

  /// Of the video, since the connection exists.
  final int? packetsReceived;
  final int? packetsLost;

  /// On the browser's own monotonic statistics clock.
  final Duration takenAt;

  @override
  List<Object?> get props => [
    pairId,
    route,
    protocol,
    roundTripTime,
    bytesReceived,
    packetsReceived,
    packetsLost,
    takenAt,
  ];

  @override
  String toString() =>
      'WebRtcTransportSample(${route?.name ?? 'unknown'}/'
      '${protocol?.name ?? 'unknown'})';
}
