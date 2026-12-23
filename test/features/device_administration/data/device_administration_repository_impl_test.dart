import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/operation_outcome.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/core/network/api_exception.dart';
import 'package:remote_control_web/features/device_administration/data/datasources/device_administration_remote_data_source.dart';
import 'package:remote_control_web/features/device_administration/data/repositories/device_administration_repository_impl.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/enrollment_code.dart';
import 'package:remote_control_web/features/devices/domain/entities/device.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/device_administration_test_doubles.dart';

class _FakeDataSource implements DeviceAdministrationRemoteDataSource {
  ApiException? error;
  final List<String> tokens = [];

  T _answer<T>(String token, T value) {
    tokens.add(token);
    final failure = error;
    if (failure != null) throw failure;
    return value;
  }

  @override
  Future<Device> createDevice({
    required DeviceFieldValues fields,
    required String token,
  }) async => _answer(token, buildDevice());

  @override
  Future<Device> updateDevice({
    required String id,
    required DeviceFieldValues changes,
    required String token,
  }) async => _answer(token, buildDevice(id: id));

  @override
  Future<Device> setDeviceActive({
    required String id,
    required bool isActive,
    required String token,
  }) async => _answer(token, buildDevice(id: id, isActive: isActive));

  @override
  Future<EnrollmentCode> createEnrollment({
    required String deviceId,
    required String token,
  }) async => _answer(
    token,
    EnrollmentCode(
      deviceId: deviceId,
      publicId: createdPublicId,
      value: secretCode,
      expiresAt: DateTime.utc(2026, 3, 11, 9, 44, 2),
    ),
  );

  @override
  Future<void> deleteDevice({
    required String id,
    required String token,
  }) async => _answer(token, null);
}

void main() {
  late _FakeDataSource source;
  late InMemoryUserTokenProvider tokens;
  late DeviceAdministrationRepositoryImpl repository;

  setUp(() {
    source = _FakeDataSource();
    tokens = InMemoryUserTokenProvider('admin-jwt');
    repository = DeviceAdministrationRepositoryImpl(
      remoteDataSource: source,
      tokenProvider: tokens,
    );
  });

  final operations =
      <
        String,
        Future<Result<Object>> Function(DeviceAdministrationRepositoryImpl)
      >{
        'create': (r) => r.createDevice(const {}),
        'update': (r) => r.updateDevice(
          id: deviceId,
          changes: const {DeviceField.deviceName: 'x'},
        ),
        'disable': (r) => r.setDeviceEnabled(id: deviceId, enabled: false),
        'issue a code': (r) => r.issueEnrollmentCode(deviceId: deviceId),
      };

  Failure failureOf(Result<Object> result) => (result as Failed).failure;

  for (final MapEntry(key: name, value: run) in operations.entries) {
    group(name, () {
      test('uses the stored User JWT', () async {
        expect(await run(repository), isA<Success<Object>>());
        expect(source.tokens, ['admin-jwt']);
      });

      for (final token in [null, '']) {
        test('without a token (${token == null ? 'none' : 'empty'}) nothing '
            'is sent', () async {
          tokens.token = token;

          expect(failureOf(await run(repository)), isA<AuthFailure>());
          expect(source.tokens, isEmpty);
        });
      }

      // status: (category, may it have been applied?, read the list again?)
      final answers = <ApiException, (Type, bool, bool)>{
        const HttpApiException(400): (ValidationFailure, false, true),
        const HttpApiException(401): (AuthFailure, false, false),
        const HttpApiException(403): (ForbiddenFailure, false, true),
        const HttpApiException(404): (NotFoundFailure, false, true),
        const HttpApiException(409): (ConflictFailure, false, true),
        const HttpApiException(429): (TooManyRequestsFailure, false, false),
        const HttpApiException(500): (ServerFailure, true, true),
        const HttpApiException(502): (ServerFailure, true, true),
        const HttpApiException(504): (ServerFailure, true, true),
        const NetworkApiException(): (NetworkFailure, true, true),
        const TimeoutApiException(): (TimeoutFailure, true, true),
        const MalformedResponseApiException(): (UnexpectedFailure, true, true),
      };
      for (final MapEntry(key: error, value: expected) in answers.entries) {
        test('$error', () async {
          source.error = error;

          final failure = failureOf(await run(repository));

          final (category, isUnknown, reloads) = expected;
          expect(failure.runtimeType, category);
          expect(failure.leavesOutcomeUnknown, isUnknown);
          expect(failure.callsForReload, reloads);
          // Nothing technical reaches the user.
          expect(failure.message, isNot(contains('Exception')));
        });
      }
    });
  }

  test('a 429 with the documented code is the same failure', () async {
    source.error = const RateLimitedApiException(
      code: 'AUTH_RATE_LIMITED',
      retryAfter: Duration(seconds: 6),
    );

    expect(
      failureOf(await repository.createDevice(const {})),
      isA<TooManyRequestsFailure>(),
    );
  });

  test('a 400 when issuing a code says the device is disabled', () async {
    source.error = const HttpApiException(400);

    final failure = failureOf(
      await repository.issueEnrollmentCode(deviceId: deviceId),
    );

    expect(failure.message, contains('deshabilitado'));
  });
}
