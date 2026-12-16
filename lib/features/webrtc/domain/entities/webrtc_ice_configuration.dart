import 'package:equatable/equatable.dart';

/// Which candidate pairs a peer connection may use.
enum WebRtcIceTransportPolicy {
  /// Direct paths first, a relay when there is no other. What the backend sends
  /// today.
  all,

  /// Only through a TURN relay.
  relay,
}

/// Temporary TURN credentials the backend issued for one end of one remote
/// session.
///
/// Secrets. They live in memory only: never written to storage, put in a BLoC
/// state, sent through signaling, shown or logged. The type exists so that they
/// cannot get out by accident: [toString] says nothing about them, and they are
/// deliberately not an [Equatable], whose `props` would hand the raw values to
/// anything generic that prints or compares.
///
/// Not hidden from the technician's own browser, which has to use them: whoever
/// controls it can read them. What bounds them is their expiry, who they are
/// issued to and the limits of the TURN server.
final class WebRtcIceCredentials {
  const WebRtcIceCredentials({
    required this.username,
    required this.credential,
  });

  final String username;
  final String credential;

  @override
  bool operator ==(Object other) =>
      other is WebRtcIceCredentials &&
      other.username == username &&
      other.credential == credential;

  @override
  int get hashCode => Object.hash(username, credential);

  @override
  String toString() => 'WebRtcIceCredentials(<redacted>)';
}

/// One ICE server entry: URLs that share the same credentials, if any.
final class WebRtcIceServer extends Equatable {
  const WebRtcIceServer(this.urls, {this.credentials});

  /// e.g. `stun:turn.example.net:3478`.
  final List<String> urls;

  /// Only for TURN.
  final WebRtcIceCredentials? credentials;

  @override
  List<Object?> get props => [urls, credentials];

  /// Without the hosts: the backend's infrastructure is nobody's business in a
  /// log.
  @override
  String toString() =>
      'WebRtcIceServer(${urls.length} url(s)'
      '${credentials == null ? '' : ', credentials: <redacted>'})';
}

/// The ICE servers and the transport policy one peer connection is built with.
///
/// They come from `GET /remote-sessions/:id/ice-config`, once per negotiation:
/// see `IceConfigurationSource`. No ICE server is written inside a widget, a
/// BLoC or the WebRTC adapter, and no TURN credential is compiled in.
///
/// Nothing here is authority: a relay that can be reached says nothing about
/// whether this technician may see or control the tablet.
final class WebRtcIceConfiguration extends Equatable {
  const WebRtcIceConfiguration({
    this.iceServers = const [],
    this.transportPolicy = WebRtcIceTransportPolicy.all,
  });

  /// The configuration described by the optional `WEBRTC_STUN_URL` define.
  ///
  /// A missing, empty or blank URL produces `iceServers: []` rather than a
  /// guessed public server: reaching a third party host must be an explicit
  /// decision of whoever builds the application.
  ///
  /// A development aid and nothing more: it only counts when the backend
  /// answered that it has no ICE server at all (`AppConfig.webRtcStunUrl`).
  factory WebRtcIceConfiguration.fromStunUrl(String? stunUrl) {
    final url = stunUrl?.trim() ?? '';
    if (url.isEmpty) return const WebRtcIceConfiguration();
    return WebRtcIceConfiguration(
      iceServers: [
        WebRtcIceServer([url]),
      ],
    );
  }

  final List<WebRtcIceServer> iceServers;
  final WebRtcIceTransportPolicy transportPolicy;

  /// LAN only: no STUN, no TURN, host candidates exclusively.
  bool get isLanOnly => iceServers.isEmpty;

  /// What this configuration offers, without a host, a username or a
  /// credential: the only form of it that may reach a log.
  String get summary {
    final urls = [for (final server in iceServers) ...server.urls];
    final turn = urls.where(_isTurn).toList();
    if (urls.isEmpty) return 'no ICE servers, policy ${transportPolicy.name}';
    final relays = turn.isEmpty
        ? ''
        : ' (${{for (final url in turn) _transportOf(url)}.join(', ')})';
    return '${urls.length - turn.length} STUN, ${turn.length} TURN$relays, '
        'policy ${transportPolicy.name}';
  }

  static bool _isTurn(String url) =>
      url.startsWith('turn:') || url.startsWith('turns:');

  static String _transportOf(String url) {
    if (url.startsWith('turns:')) return 'tls';
    return url.endsWith('?transport=tcp') ? 'tcp' : 'udp';
  }

  @override
  List<Object?> get props => [iceServers, transportPolicy];

  @override
  String toString() => 'WebRtcIceConfiguration($summary)';
}
