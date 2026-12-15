import '../entities/ice_configuration_answer.dart';

/// `GET /remote-sessions/:id/ice-config`, as this technician.
abstract interface class IceConfigurationRepository {
  /// One request, with no retry of its own. Never throws.
  ///
  /// [abandoned] cancels it when it completes; whatever it would have answered
  /// is then of no interest to anybody.
  Future<IceConfigurationAnswer> request(
    String remoteSessionId, {
    required Future<void> abandoned,
  });
}
