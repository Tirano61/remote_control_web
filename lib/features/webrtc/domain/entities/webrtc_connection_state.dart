/// State of the `RTCPeerConnection`, as this application models it.
///
/// It mirrors the states a browser reports, kept as a domain enum so that
/// nothing above the data layer imports `package:flutter_webrtc`.
enum WebRtcPeerConnectionState {
  /// Created, nothing negotiated yet (`new`).
  fresh,

  /// ICE is checking candidate pairs (`connecting`).
  connecting,

  /// At least one candidate pair works: the peers can talk (`connected`).
  connected,

  /// Connectivity was lost but may come back on its own (`disconnected`).
  ///
  /// Transient. It must never destroy a peer connection by itself.
  disconnected,

  /// Terminal for this negotiation: ICE gave up (`failed`).
  failed,

  /// The peer connection was closed (`closed`).
  closed,
}

/// State of the ICE agent, apart from the peer connection that aggregates it
/// with DTLS.
///
/// The two do not change together and neither order is guaranteed: ICE may be
/// `connected` while DTLS is still securing the path, and ICE may stay `new`
/// for ever — it never reaches `failed` — when the peer connection has no local
/// candidate at all. Nothing is decided on it: it says *where* a negotiation
/// was stuck.
enum WebRtcIceConnectionState {
  /// Nothing to check yet, or nothing to check with (`new`).
  fresh,
  checking,
  connected,
  completed,
  disconnected,
  failed,
  closed,
}

/// State of an `RTCDataChannel`.
///
/// Tracked apart from [WebRtcPeerConnectionState] on purpose: a connected peer
/// connection does not guarantee that the SCTP channel is already open.
enum WebRtcDataChannelState { connecting, open, closing, closed }
