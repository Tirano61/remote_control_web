import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:remote_control_web/features/webrtc/data/mappers/rtc_transport_stats_mapper.dart';
import 'package:remote_control_web/features/webrtc/domain/entities/webrtc_transport_sample.dart';

/// The shapes are the ones Chrome gives, addresses included: they must not get
/// out.
void main() {
  rtc.StatsReport report(
    String id,
    String type,
    Map<String, Object?> values, {
    double timestamp = 1797345600123.5,
  }) => rtc.StatsReport(id, type, timestamp, {'id': id, ...values});

  rtc.StatsReport transport([String? pair = 'CP1']) =>
      report('T01', 'transport', {'selectedCandidatePairId': ?pair});

  rtc.StatsReport pair(
    String id, {
    String local = 'L1',
    String remote = 'R1',
    String state = 'succeeded',
    Map<String, Object?> more = const {},
  }) => report(id, 'candidate-pair', {
    'localCandidateId': local,
    'remoteCandidateId': remote,
    'state': state,
    'nominated': true,
    ...more,
  });

  rtc.StatsReport local(
    String id,
    String type, {
    String protocol = 'udp',
    String? relayProtocol,
  }) => report(id, 'local-candidate', {
    'candidateType': type,
    'protocol': protocol,
    'relayProtocol': ?relayProtocol,
    'address': '192.168.1.20',
    'port': 50123,
    if (type == 'relay') 'url': 'turn:turn.example.net:3478?transport=udp',
  });

  rtc.StatsReport remote(String id, String type) => report(
    id,
    'remote-candidate',
    {'candidateType': type, 'protocol': 'udp', 'address': '203.0.113.9'},
  );

  test('a direct connection', () {
    final sample = RtcTransportStatsMapper.read([
      transport(),
      pair('CP1', more: {'currentRoundTripTime': 0.004, 'bytesReceived': 5000}),
      local('L1', 'host'),
      remote('R1', 'host'),
      report('V1', 'inbound-rtp', {
        'kind': 'video',
        'packetsReceived': 990,
        'packetsLost': 10,
      }),
    ])!;

    expect(sample.route, WebRtcTransportRoute.direct);
    expect(sample.protocol, WebRtcTransportProtocol.udp);
    expect(sample.roundTripTime, const Duration(milliseconds: 4));
    expect(sample.bytesReceived, 5000);
    expect(sample.packetsReceived, 990);
    expect(sample.packetsLost, 10);
    expect(
      sample.takenAt,
      const Duration(milliseconds: 1797345600123, microseconds: 500),
    );
  });

  group('a relayed connection', () {
    for (final (relayProtocol, expected) in [
      ('udp', WebRtcTransportProtocol.udp),
      ('tcp', WebRtcTransportProtocol.tcp),
      ('tls', WebRtcTransportProtocol.tls),
    ]) {
      test('reserved by this browser over $relayProtocol', () {
        final sample = RtcTransportStatsMapper.read([
          transport(),
          pair('CP1'),
          // `protocol` is the relayed side, always UDP.
          local('L1', 'relay', relayProtocol: relayProtocol),
          remote('R1', 'host'),
        ])!;
        expect(sample.route, WebRtcTransportRoute.relay);
        expect(sample.protocol, expected);
      });
    }

    test('reserved by the tablet', () {
      final sample = RtcTransportStatsMapper.read([
        transport(),
        pair('CP1'),
        local('L1', 'host'),
        remote('R1', 'relay'),
      ])!;
      expect(sample.route, WebRtcTransportRoute.relay);
      expect(sample.protocol, WebRtcTransportProtocol.udp);
    });
  });

  group('peer reflexive candidates', () {
    for (final (relayProtocol, expected) in [
      ('udp', WebRtcTransportProtocol.udp),
      ('tcp', WebRtcTransportProtocol.tcp),
    ]) {
      test(
        'the relay of this browser, over $relayProtocol, that the tablet saw '
        'at another address (T10A, TURN behind a NAT)',
        () {
          final sample = RtcTransportStatsMapper.read([
            transport(),
            pair('CP1'),
            local('L1', 'prflx', relayProtocol: relayProtocol),
            remote('R1', 'host'),
          ])!;
          expect(sample.route, WebRtcTransportRoute.relay);
          expect(sample.protocol, expected);
        },
      );
    }

    test('this browser behind its own NAT: direct', () {
      final sample = RtcTransportStatsMapper.read([
        transport(),
        pair('CP1'),
        local('L1', 'prflx'),
        remote('R1', 'srflx'),
      ])!;
      expect(sample.route, WebRtcTransportRoute.direct);
      expect(sample.protocol, WebRtcTransportProtocol.udp);
    });

    test('an address the tablet never announced: not known, and the rest is '
        'still told', () {
      final sample = RtcTransportStatsMapper.read([
        transport(),
        pair('CP1', more: {'currentRoundTripTime': 0.05}),
        local('L1', 'host'),
        remote('R1', 'prflx'),
      ])!;
      expect(sample.route, isNull);
      expect(sample.protocol, WebRtcTransportProtocol.udp);
      expect(sample.roundTripTime, const Duration(milliseconds: 50));
    });

    test('unless the relay is of this browser', () {
      final sample = RtcTransportStatsMapper.read([
        transport(),
        pair('CP1'),
        local('L1', 'relay', relayProtocol: 'udp'),
        remote('R1', 'prflx'),
      ])!;
      expect(sample.route, WebRtcTransportRoute.relay);
    });
  });

  test('a relay candidate that was gathered, and a relay pair that works, say '
      'nothing: the selected one is direct', () {
    final sample = RtcTransportStatsMapper.read([
      pair('CP9', local: 'L9'),
      local('L9', 'relay', relayProtocol: 'udp'),
      transport(),
      pair('CP1'),
      local('L1', 'prflx'),
      remote('R1', 'srflx'),
    ])!;
    expect(sample.route, WebRtcTransportRoute.direct);
    expect(sample.pairId, 'CP1');
  });

  group('not available', () {
    test('nothing at all', () {
      expect(RtcTransportStatsMapper.read([]), isNull);
    });

    test('no pair selected yet, however many succeeded', () {
      expect(
        RtcTransportStatsMapper.read([
          transport(null),
          pair('CP1'),
          local('L1', 'relay', relayProtocol: 'udp'),
          remote('R1', 'host'),
        ]),
        isNull,
      );
    });

    test('a selected pair that is not in the report', () {
      expect(
        RtcTransportStatsMapper.read([transport('gone'), pair('CP1')]),
        isNull,
      );
    });

    test('a pair whose candidates are not there', () {
      expect(
        RtcTransportStatsMapper.read([
          transport(),
          pair('CP1'),
          local('L1', 'host'),
        ]),
        isNull,
      );
    });
  });

  test('a browser that marks the pair itself (Firefox)', () {
    final sample = RtcTransportStatsMapper.read([
      pair('CP1', more: {'selected': false}),
      pair('CP2', local: 'L2', more: {'selected': true}),
      local('L1', 'host'),
      local('L2', 'relay', relayProtocol: 'tcp'),
      remote('R1', 'host'),
    ])!;
    expect(sample.pairId, 'CP2');
    expect(sample.route, WebRtcTransportRoute.relay);
  });

  test('what the browser does not give stays unknown', () {
    final sample = RtcTransportStatsMapper.read([
      transport(),
      pair(
        'CP1',
        more: {'currentRoundTripTime': double.nan, 'bytesReceived': 'many'},
      ),
      local('L1', 'relay'),
      remote('R1', 'host'),
      report('A1', 'inbound-rtp', {'kind': 'audio', 'packetsReceived': 1}),
    ])!;
    expect(sample.route, WebRtcTransportRoute.relay);
    expect(sample.protocol, isNull);
    expect(sample.roundTripTime, isNull);
    expect(sample.bytesReceived, isNull);
    expect(sample.packetsReceived, isNull);
    expect(sample.packetsLost, isNull);
  });

  test('no address, port or server gets out', () {
    final sample = RtcTransportStatsMapper.read([
      transport(),
      pair('CP1'),
      local('L1', 'relay', relayProtocol: 'udp'),
      remote('R1', 'host'),
    ])!;
    final everything = '$sample ${sample.props}';
    for (final private in ['192.168', '203.0.113', '50123', 'example.net']) {
      expect(everything, isNot(contains(private)));
    }
  });
}
