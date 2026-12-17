/// Backend configuration of the application.
///
/// The backend base URL is the single place where the host of
/// `remote_control_backend` is defined. It must never be hardcoded anywhere
/// else in the application.
///
/// It comes from the compile-time defines, read and checked by
/// `resolveBuildConfiguration` in `build_configuration.dart`:
///
/// ```bash
/// # development: no define means http://localhost:3000
/// flutter run -d chrome --dart-define=BACKEND_BASE_URL=http://localhost:3000
/// flutter build web --dart-define=BACKEND_BASE_URL=https://w4qb7jsw-3000.brs.devtunnels.ms
///
/// # production: no default at all, https only (docs/GITHUB_ACTIONS_DEPLOYMENT.md)
/// flutter build web --release --dart-define-from-file=config/production.json
/// ```
///
/// The ICE servers of WebRTC are **not** configured here: the backend gives them
/// for each negotiation (`GET /remote-sessions/:id/ice-config`), TURN
/// credentials included. An optional STUN server can still be given to a
/// development build, and it only counts when the backend has none:
///
/// ```bash
/// flutter run -d chrome --dart-define=WEBRTC_STUN_URL=stun:stun.l.google.com:19302
/// ```
class AppConfig {
  const AppConfig({
    required this.backendBaseUrl,
    this.webRtcStunUrl = '',
    this.connectTimeout = defaultConnectTimeout,
    this.receiveTimeout = defaultReceiveTimeout,
    this.sendTimeout = defaultSendTimeout,
  });

  /// What a development build uses when it is given no `BACKEND_BASE_URL`.
  /// A production build never uses it.
  static const String defaultBackendBaseUrl = 'http://localhost:3000';

  static const Duration defaultConnectTimeout = Duration(seconds: 10);
  static const Duration defaultReceiveTimeout = Duration(seconds: 15);
  static const Duration defaultSendTimeout = Duration(seconds: 15);

  /// Raw base URL as configured, e.g. `http://localhost:3000`.
  final String backendBaseUrl;

  /// Optional STUN server, e.g. `stun:stun.l.google.com:19302`. A development
  /// aid.
  ///
  /// It is used in one case only: the backend answered `200` with
  /// `iceServers: []`. One server from the backend is enough for this to be
  /// ignored — the two are never mixed — and it never covers for a request that
  /// failed or was refused. There is no define for TURN and there must be none:
  /// a credential compiled into a web bundle is not a credential.
  final String webRtcStunUrl;

  final Duration connectTimeout;
  final Duration receiveTimeout;
  final Duration sendTimeout;

  /// Base URL without a trailing slash, so paths can be appended safely.
  ///
  /// The backend registers no global prefix: routes are mounted at the root
  /// of the HTTP server (`<base>/auth/login`).
  String get normalizedBackendBaseUrl {
    var url = backendBaseUrl.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  /// The configured STUN URL, or `null` when there is none.
  String? get normalizedWebRtcStunUrl {
    final url = webRtcStunUrl.trim();
    return url.isEmpty ? null : url;
  }

  /// URL of a Socket.IO namespace, derived from the very same base URL.
  ///
  /// Socket.IO runs on the same host and port as the HTTP API, at the default
  /// `/socket.io` path, so there is no second host to configure and none may
  /// be hardcoded: `http://localhost:3000` and a Dev Tunnel URL both work by
  /// changing `BACKEND_BASE_URL` alone.
  String socketNamespaceUrl(String namespace) {
    final path = namespace.startsWith('/') ? namespace : '/$namespace';
    return '$normalizedBackendBaseUrl$path';
  }
}
