import '../../../webrtc/domain/entities/webrtc_transport_sample.dart';

/// Shown instead of a route the browser does not name. Never a guess.
const String kTransportUnavailableLabel = 'Transporte no disponible';

String transportRouteLabel(WebRtcTransportRoute? route) => switch (route) {
  WebRtcTransportRoute.direct => 'Directo',
  WebRtcTransportRoute.relay => 'TURN',
  null => kTransportUnavailableLabel,
};

String transportProtocolLabel(WebRtcTransportProtocol protocol) =>
    protocol.name.toUpperCase();

/// "4 ms".
String roundTripTimeLabel(Duration value) =>
    value < const Duration(milliseconds: 1)
    ? '< 1 ms'
    : '${(value.inMicroseconds / 1000).round()} ms';

/// "850 kbit/s", "5,9 Mbit/s".
String bitrateLabel(int bitsPerSecond) => bitsPerSecond < 1000000
    ? '${(bitsPerSecond / 1000).round()} kbit/s'
    : '${_decimal(bitsPerSecond / 1000000)} Mbit/s';

/// "0 %", "< 0,1 %", "2,4 %".
String packetLossLabel(double ratio) {
  final percent = ratio * 100;
  if (percent <= 0) return '0 %';
  if (percent < 0.1) return '< 0,1 %';
  return '${_decimal(percent)} %';
}

String _decimal(double value) =>
    value.toStringAsFixed(1).replaceFirst('.', ',');
