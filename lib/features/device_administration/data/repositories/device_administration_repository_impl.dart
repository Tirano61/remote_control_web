import '../../../../core/auth/user_token_provider.dart';
import '../../../../core/error/api_failure_mapper.dart';
import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../../core/network/api_exception.dart';
import '../../../devices/domain/entities/device.dart';
import '../../domain/entities/device_field.dart';
import '../../domain/entities/enrollment_code.dart';
import '../../domain/failures/device_administration_failures.dart';
import '../../domain/repositories/device_administration_repository.dart';
import '../datasources/device_administration_remote_data_source.dart';

/// Implements the administrative operations on top of REST.
///
/// Like every repository, it is the only place of its feature that handles the
/// User JWT. It decides nothing about roles: the backend does, on each request.
class DeviceAdministrationRepositoryImpl
    implements DeviceAdministrationRepository {
  const DeviceAdministrationRepositoryImpl({
    required DeviceAdministrationRemoteDataSource remoteDataSource,
    required UserTokenProvider tokenProvider,
  }) : _remoteDataSource = remoteDataSource,
       _tokenProvider = tokenProvider;

  final DeviceAdministrationRemoteDataSource _remoteDataSource;
  final UserTokenProvider _tokenProvider;

  static const Failure _invalidFields = ValidationFailure(
    'El servidor rechazó los datos del dispositivo. Revísalos y vuelve a '
    'intentarlo.',
  );

  @override
  Future<Result<Device>> createDevice(DeviceFieldValues fields) =>
      _authenticated(
        (token) => _remoteDataSource.createDevice(fields: fields, token: token),
        onInvalid: _invalidFields,
      );

  @override
  Future<Result<Device>> updateDevice({
    required String id,
    required DeviceFieldValues changes,
  }) => _authenticated(
    (token) =>
        _remoteDataSource.updateDevice(id: id, changes: changes, token: token),
    onInvalid: _invalidFields,
  );

  @override
  Future<Result<Device>> setDeviceEnabled({
    required String id,
    required bool enabled,
  }) => _authenticated(
    (token) => _remoteDataSource.setDeviceActive(
      id: id,
      isActive: enabled,
      token: token,
    ),
    onInvalid: const ValidationFailure(
      'El servidor rechazó el cambio de estado del dispositivo.',
    ),
  );

  @override
  Future<Result<EnrollmentCode>> issueEnrollmentCode({
    required String deviceId,
  }) => _authenticated(
    (token) =>
        _remoteDataSource.createEnrollment(deviceId: deviceId, token: token),
    // The request has no body and the id comes from the backend, so the only
    // documented `400` left is a device that is not active.
    onInvalid: const ValidationFailure(
      'El dispositivo está deshabilitado: habilítalo para poder generar un '
      'código.',
    ),
  );

  /// The answers of `docs/backend/ENDPOINTS.md`, "DELETE /devices/:id":
  ///
  /// ```text
  /// 204                               deleted
  /// 400, 401, 403                     as every administrative request
  /// 404 DEVICE_NOT_FOUND              it was not there any more
  /// 409 DEVICE_ACTIVE_ASSISTANCE      nothing applied: an assistance is live
  /// 500 DEVICE_REVOCATION_INCOMPLETE  deleted; repeating completes it
  /// 500, network, timeout             not known here: the answer of a proxy
  ///                                   and a lost one look the same
  /// ```
  @override
  Future<Result<void>> deleteDevice({required String id}) => _authenticated(
    (token) => _remoteDataSource.deleteDevice(id: id, token: token),
    onInvalid: const ValidationFailure(
      'El servidor rechazó el identificador del dispositivo y no lo eliminó.',
    ),
    documented: (exception) => switch (exception) {
      HttpApiException(statusCode: 404, code: 'DEVICE_NOT_FOUND') =>
        kDeviceAlreadyDeleted,
      HttpApiException(code: 'DEVICE_ACTIVE_ASSISTANCE') =>
        const DeviceActiveAssistanceFailure(),
      HttpApiException(code: 'DEVICE_REVOCATION_INCOMPLETE') =>
        const DeviceRevocationIncompleteFailure(),
      _ => null,
    },
  );

  /// [documented]: the errors of the operation that the contract gives a code
  /// to, before the generic reading of the status.
  Future<Result<T>> _authenticated<T>(
    Future<T> Function(String token) request, {
    required Failure onInvalid,
    Failure? Function(ApiException exception)? documented,
  }) async {
    final token = await _tokenProvider.currentToken();
    if (token == null || token.isEmpty) return const Failed(AuthFailure());

    try {
      return Success(await request(token));
    } on ApiException catch (exception) {
      final known = documented?.call(exception);
      if (known != null) return Failed(known);
      return Failed(
        failureFromApiException(
          exception,
          overrides: (statusCode) => switch (statusCode) {
            400 => onInvalid,
            403 => const ForbiddenFailure(
              'El servidor no te autoriza a administrar dispositivos.',
            ),
            404 => const NotFoundFailure(
              'El dispositivo ya no existe en el servidor.',
            ),
            // Documented for any request, without a code: the reverse proxy.
            429 => const TooManyRequestsFailure(),
            _ => null,
          },
        ),
      );
    }
  }
}
