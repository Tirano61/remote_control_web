import 'package:equatable/equatable.dart';

import '../entities/ice_configuration_answer.dart';
import '../entities/webrtc_ice_configuration.dart';

/// Where a negotiation gets its ICE configuration, right before its peer
/// connection is created.
///
/// It answers one question — which servers — and no other. A configuration is
/// not authority: it does not allow a negotiation, a command or a picture.
abstract interface class IceConfigurationSource {
  /// The configuration for a **new** peer connection of [remoteSessionId].
  ///
  /// Never throws and always completes, in bounded time. One at a time: asking
  /// again abandons whatever was still being asked for.
  Future<IceConfigurationOutcome> obtain(String remoteSessionId);

  /// Nobody waits for the answer any more: the request is cancelled and what it
  /// answers is dropped. What was issued before stays.
  void abandon();

  /// The authority behind it is gone — the session is over, the user signed out
  /// or was revoked: the same, and no credential is kept.
  void forget();
}

/// What a negotiation gets.
sealed class IceConfigurationOutcome extends Equatable {
  const IceConfigurationOutcome();

  @override
  List<Object?> get props => const [];
}

/// Build the peer connection with [configuration], as it comes.
final class IceConfigurationReady extends IceConfigurationOutcome {
  const IceConfigurationReady(this.configuration);

  final WebRtcIceConfiguration configuration;

  @override
  List<Object?> get props => [configuration];
}

/// The backend said no. No peer connection.
final class IceConfigurationDenied extends IceConfigurationOutcome {
  const IceConfigurationDenied(this.reason);

  final IceConfigurationRefusal reason;

  @override
  List<Object?> get props => [reason];
}

/// The backend could not be asked, or its answer could not be used, and nothing
/// issued before is valid. No peer connection either; a later negotiation may
/// do better.
final class IceConfigurationNotObtained extends IceConfigurationOutcome {
  const IceConfigurationNotObtained();
}

/// Given up on by whoever asked.
final class IceConfigurationAbandoned extends IceConfigurationOutcome {
  const IceConfigurationAbandoned();
}
