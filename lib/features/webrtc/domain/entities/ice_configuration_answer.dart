import 'package:equatable/equatable.dart';

import 'issued_ice_configuration.dart';

/// How one request for an ICE configuration ended.
///
/// The categories are the reactions they call for, not HTTP statuses: the
/// statuses stay in the data layer.
sealed class IceConfigurationAnswer extends Equatable {
  const IceConfigurationAnswer();

  @override
  List<Object?> get props => const [];
}

/// `200`, and everything in it matches the contract.
final class IceConfigurationIssued extends IceConfigurationAnswer {
  const IceConfigurationIssued(this.issued);

  final IssuedIceConfiguration issued;

  @override
  List<Object?> get props => [issued];
}

/// The backend answered and said no. It is final for the negotiation that asked,
/// and never a reason to connect without its configuration.
final class IceConfigurationRefused extends IceConfigurationAnswer {
  const IceConfigurationRefused(this.reason);

  final IceConfigurationRefusal reason;

  @override
  List<Object?> get props => [reason];
}

enum IceConfigurationRefusal {
  /// `401`, or no User JWT to ask with. The session of the user is in doubt.
  unauthorized,

  /// `403`: authenticated, without access to the console.
  forbidden,

  /// `404`: no such session for this technician. It may not exist, or belong
  /// to another one.
  notFound,

  /// `409`: this technician's session is CLOSED.
  sessionClosed,

  /// `400` or any other `4xx`.
  rejected;

  /// Whether it says something about the user rather than about the session.
  bool get isAboutUser => this == unauthorized || this == forbidden;
}

/// Nothing was learnt: no network, a timeout, a `5xx`, a `429`. Worth asking
/// again later.
final class IceConfigurationUnavailable extends IceConfigurationAnswer {
  const IceConfigurationUnavailable({this.retryAfter});

  /// The wait the backend asked for (`429 ICE_CONFIG_RATE_LIMITED`).
  final Duration? retryAfter;

  @override
  List<Object?> get props => [retryAfter];
}

/// `200`, but not the documented response. None of it is used.
final class IceConfigurationMalformed extends IceConfigurationAnswer {
  const IceConfigurationMalformed();
}
