import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import '../../domain/entities/webrtc_transport_sample.dart';

/// Reads the selected transport out of `RTCPeerConnection.getStats()`.
///
/// ```text
/// transport.selectedCandidatePairId -> candidate-pair
///   localCandidateId / remoteCandidateId -> candidateType, protocol,
///                                           relayProtocol
///   currentRoundTripTime, bytesReceived
/// inbound-rtp (video) -> packetsReceived, packetsLost
/// ```
///
/// The statistics also hold addresses, ports and TURN URLs. They are not read:
/// nothing of them leaves this class.
final class RtcTransportStatsMapper {
  const RtcTransportStatsMapper._();

  /// `null` when the browser does not say which pair is in use. It is not
  /// guessed: several pairs may have `succeeded`, and a `relay` candidate among
  /// them says nothing about the one that carries the packets.
  static WebRtcTransportSample? read(List<rtc.StatsReport> reports) {
    final pair = _selectedPair(reports);
    if (pair == null) return null;

    final local = _byId(reports, pair.values['localCandidateId']);
    final remote = _byId(reports, pair.values['remoteCandidateId']);
    final localType = local?.values['candidateType'];
    final remoteType = remote?.values['candidateType'];
    if (localType is! String || remoteType is! String) return null;

    // The relay of this browser, also when the tablet sees it at another address:
    // with the TURN server behind a NAT, ICE calls that same relay `prflx` (peer
    // reflexive), and only `relayProtocol` still says where it comes from. Seen on
    // the T10A: every byte through TURN, and not one candidate named `relay`.
    final relayProtocol = local?.values['relayProtocol'];
    final isRelayedHere = localType == _relay || relayProtocol is String;
    final video = _inboundVideo(reports);
    return WebRtcTransportSample(
      pairId: pair.id,
      route: isRelayedHere || remoteType == _relay
          ? WebRtcTransportRoute.relay
          // The same, seen from here: an address the tablet never announced may be
          // its NAT or its relay behind one. Nothing tells them apart.
          : remoteType == _peerReflexive
          ? null
          : WebRtcTransportRoute.direct,
      // Of a relay this browser reserved, `protocol` is always the UDP of the
      // relayed side; how it reaches the server is `relayProtocol`.
      protocol: _protocol(
        isRelayedHere ? relayProtocol : local?.values['protocol'],
      ),
      roundTripTime: _seconds(pair.values['currentRoundTripTime']),
      bytesReceived: _count(pair.values['bytesReceived']),
      packetsReceived: _count(video?.values['packetsReceived']),
      packetsLost: _count(video?.values['packetsLost']),
      takenAt: Duration(microseconds: (pair.timestamp * 1000).round()),
    );
  }

  static const String _relay = 'relay';
  static const String _peerReflexive = 'prflx';

  static rtc.StatsReport? _selectedPair(List<rtc.StatsReport> reports) {
    // One transport: audio is not negotiated and everything is bundled.
    for (final report in reports) {
      if (report.type != 'transport') continue;
      final pair = _byId(reports, report.values['selectedCandidatePairId']);
      if (pair != null) return pair;
    }
    // Firefox marks the pair itself instead.
    for (final report in reports) {
      if (report.type == 'candidate-pair' &&
          report.values['selected'] == true) {
        return report;
      }
    }
    return null;
  }

  static rtc.StatsReport? _inboundVideo(List<rtc.StatsReport> reports) {
    for (final report in reports) {
      if (report.type == 'inbound-rtp' && report.values['kind'] == 'video') {
        return report;
      }
    }
    return null;
  }

  static rtc.StatsReport? _byId(List<rtc.StatsReport> reports, Object? id) {
    if (id is! String) return null;
    for (final report in reports) {
      if (report.id == id) return report;
    }
    return null;
  }

  static WebRtcTransportProtocol? _protocol(Object? value) => switch (value) {
    'udp' => WebRtcTransportProtocol.udp,
    'tcp' => WebRtcTransportProtocol.tcp,
    'tls' => WebRtcTransportProtocol.tls,
    _ => null,
  };

  static Duration? _seconds(Object? value) =>
      value is num && value.isFinite && value >= 0
      ? Duration(microseconds: (value * Duration.microsecondsPerSecond).round())
      : null;

  static int? _count(Object? value) =>
      value is num && value.isFinite ? value.toInt() : null;
}
