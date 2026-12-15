part of 'webrtc_transport_cubit.dart';

/// What the technician may be told about the transport. What is not known is
/// `null`, and shown as not known.
final class WebRtcTransportState extends Equatable {
  const WebRtcTransportState({
    this.route,
    this.protocol,
    this.roundTripTime,
    this.bitsPerSecond,
    this.packetLoss,
  });

  /// No connection, nobody looking, or the browser does not say.
  static const WebRtcTransportState unavailable = WebRtcTransportState();

  /// `null` also with a connection that works, when nothing tells a direct path
  /// from a relay of the tablet. The rest is known all the same.
  final WebRtcTransportRoute? route;
  final WebRtcTransportProtocol? protocol;
  final Duration? roundTripTime;

  /// Received, over the last interval. Needs two samples.
  final int? bitsPerSecond;

  /// From 0 to 1, since the connection exists.
  final double? packetLoss;

  @override
  List<Object?> get props => [
    route,
    protocol,
    roundTripTime,
    bitsPerSecond,
    packetLoss,
  ];
}
