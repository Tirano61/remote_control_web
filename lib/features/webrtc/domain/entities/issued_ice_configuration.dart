import 'package:equatable/equatable.dart';

import 'webrtc_ice_configuration.dart';

/// How long the TURN credentials of a configuration are good for.
///
/// Both values describe the same instant. Validity is computed from [ttl],
/// counted from the moment the request left; [expiresAt] is the server's clock,
/// which this browser may not agree with, and is informative.
final class IceCredentialValidity extends Equatable {
  const IceCredentialValidity({required this.ttl, required this.expiresAt});

  final Duration ttl;
  final DateTime expiresAt;

  @override
  List<Object?> get props => [ttl, expiresAt];
}

/// An ICE configuration as the backend issued it to this technician for one
/// remote session.
final class IssuedIceConfiguration extends Equatable {
  const IssuedIceConfiguration({
    required this.remoteSessionId,
    required this.configuration,
    this.validity,
  });

  /// The session it was issued for. It is not valid for any other.
  final String remoteSessionId;

  final WebRtcIceConfiguration configuration;

  /// `null` when it carries no credentials: then nothing in it expires.
  final IceCredentialValidity? validity;

  @override
  List<Object?> get props => [remoteSessionId, configuration, validity];

  @override
  String toString() =>
      'IssuedIceConfiguration($remoteSessionId, ${configuration.summary}, '
      'ttl: ${validity?.ttl.inSeconds} s)';
}
