import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/operation_outcome.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/user_administration/data/datasources/user_administration_remote_data_source.dart';
import 'package:remote_control_web/features/user_administration/data/repositories/user_administration_repository_impl.dart';
import 'package:remote_control_web/features/user_administration/domain/entities/administered_user.dart';
import 'package:remote_control_web/features/user_administration/domain/entities/new_user.dart';
import 'package:remote_control_web/features/user_administration/domain/entities/user_list_request.dart';
import 'package:remote_control_web/features/user_administration/domain/failures/user_administration_failures.dart';

import '../../../support/console_test_doubles.dart';
import '../../../support/recording_api.dart';
import '../../../support/user_administration_test_doubles.dart';

/// The exact requests and answers of `docs/backend/ENDPOINTS.md`.
void main() {
  const ana = {
    'id': anaId,
    'email': 'ana@example.com',
    'fullName': 'Ana Torres',
    'roles': ['tecnico'],
    'isActive': true,
  };
  final request = UserListRequest(filters: UserFilters(), page: 1, limit: 20);
  final newUser = NewUser(
    fullName: 'Ana Torres',
    email: 'ana@example.com',
    password: secretPassword,
    roles: {UserRole.tecnico, UserRole.admin},
  );

  ({
    UserAdministrationRepositoryImpl repository,
    RecordingAdapter adapter,
    InMemoryUserTokenProvider tokens,
  })
  build({int statusCode = 200, Object? body = ana}) {
    final api = buildRecordingClient(
      statusCode: statusCode,
      body: jsonEncode(body),
    );
    final tokens = InMemoryUserTokenProvider('admin-jwt');
    return (
      repository: UserAdministrationRepositoryImpl(
        remoteDataSource: UserAdministrationRemoteDataSourceImpl(
          apiClient: api.client,
        ),
        tokenProvider: tokens,
      ),
      adapter: api.adapter,
      tokens: tokens,
    );
  }

  Map<String, Object?> page(List<Object?> items) => {
    'items': items,
    'page': 1,
    'limit': 20,
    'total': items.length,
    'totalPages': 1,
  };

  group('GET /auth/users', () {
    test('only page and limit when nothing is filtered', () async {
      final t = build(body: page([ana]));

      final result = await t.repository.loadUsers(request);

      final sent = t.adapter.captured!;
      expect(sent.method, 'GET');
      expect(sent.uri.path, '/auth/users');
      expect(sent.uri.queryParameters, {'page': '1', 'limit': '20'});
      expect(sent.headers['Authorization'], 'Bearer admin-jwt');
      final answered = (result as Success<UserPage>).value;
      expect(answered.items.single, buildAdministeredUser());
      expect(answered.total, 1);
    });

    test('every filter, written as the backend reads it', () async {
      final t = build(body: page(const []));

      await t.repository.loadUsers(
        UserListRequest(
          filters: UserFilters(
            search: '  Tórres & Cía \u0000',
            role: UserRole.tecnico,
            isActive: false,
          ),
          page: 3,
          limit: 50,
        ),
      );

      expect(t.adapter.captured!.uri.queryParameters, {
        'page': '3',
        'limit': '50',
        'role': 'tecnico',
        'isActive': 'false',
        'search': 'Tórres & Cía',
      });
    });

    test(
      'a role this console does not know is kept, and grants nothing',
      () async {
        final t = build(
          body: page([
            {
              ...ana,
              'roles': ['auditor'],
            },
          ]),
        );

        final result = await t.repository.loadUsers(request);

        final user = (result as Success<UserPage>).value.items.single;
        expect(user.roles.single.wireValue, 'auditor');
        expect(user.roles.grantsTechnicianConsoleAccess, isFalse);
      },
    );

    for (final (label, body) in [
      ('no items', {...page(const [])}..remove('items')),
      ('a total that is not a number', {...page(const []), 'total': '1'}),
      (
        'an account without isActive',
        page([
          {...ana}..remove('isActive'),
        ]),
      ),
      (
        'an account without id',
        page([
          {...ana, 'id': null},
        ]),
      ),
      (
        'roles that are not text',
        page([
          {
            ...ana,
            'roles': [1],
          },
        ]),
      ),
      ('an account that is not an object', page(const ['ana'])),
    ]) {
      test('an answer with $label is an error, not a guess', () async {
        final result = await build(body: body).repository.loadUsers(request);
        expect((result as Failed<UserPage>).failure, isA<UnexpectedFailure>());
      });
    }
  });

  group('POST /auth/register', () {
    test('sends the four documented fields', () async {
      final t = build(statusCode: 201);

      final result = await t.repository.createUser(newUser);

      expect(t.adapter.captured!.method, 'POST');
      expect(t.adapter.captured!.uri.path, '/auth/register');
      expect(t.adapter.captured!.headers['Authorization'], 'Bearer admin-jwt');
      expect(jsonDecode(t.adapter.capturedBody!), {
        'email': 'ana@example.com',
        'password': secretPassword,
        'fullName': 'Ana Torres',
        'roles': ['tecnico', 'admin'],
      });
      expect(
        (result as Success<AdministeredUser>).value,
        buildAdministeredUser(),
      );
    });

    test('a token in the answer of an older backend goes nowhere', () async {
      final t = build(
        statusCode: 201,
        body: {...ana, 'token': 'token-of-the-created-account'},
      );

      final result = await t.repository.createUser(newUser);

      expect(
        (result as Success<AdministeredUser>).value,
        buildAdministeredUser(),
      );
      expect(await t.tokens.currentToken(), 'admin-jwt');
    });
  });

  test('PATCH /auth/users/:id sends isActive and nothing else', () async {
    final t = build(body: {...ana, 'isActive': false});

    final result = await t.repository.setUserActive(id: anaId, isActive: false);

    expect(t.adapter.captured!.method, 'PATCH');
    expect(t.adapter.captured!.uri.path, '/auth/users/$anaId');
    expect(t.adapter.capturedBody, '{"isActive":false}');
    expect((result as Success<AdministeredUser>).value.isActive, isFalse);
  });

  group('errors', () {
    Future<Failure> failureOf(int statusCode, [String? code]) async {
      final t = build(
        statusCode: statusCode,
        body: {
          'statusCode': statusCode,
          'code': ?code,
          'message': 'internal detail of the backend',
        },
      );
      final result = await t.repository.createUser(newUser);
      return (result as Failed<AdministeredUser>).failure;
    }

    test('a repeated email is told apart from a bad request', () async {
      final taken = await failureOf(400, 'USER_EMAIL_TAKEN');
      expect(taken, isA<UserEmailTakenFailure>());
      expect(taken.leavesOutcomeUnknown, isFalse);

      final invalid = await failureOf(400);
      expect(invalid, isA<ValidationFailure>());
      expect(invalid, isNot(isA<UserEmailTakenFailure>()));
    });

    test('each documented status', () async {
      expect(await failureOf(401), isA<AuthFailure>());
      expect(await failureOf(403), isA<ForbiddenFailure>());
      expect(await failureOf(404), isA<NotFoundFailure>());
      expect(await failureOf(409), isA<ConflictFailure>());
      expect(
        (await failureOf(409, 'USER_SELF_DEACTIVATION')).message,
        'No puedes desactivar tu propia cuenta.',
      );
      expect(await failureOf(429), isA<TooManyRequestsFailure>());
      expect(await failureOf(500), isA<ServerFailure>());
      expect(
        await failureOf(500, 'USER_REVOCATION_INCOMPLETE'),
        isA<UserRevocationIncompleteFailure>(),
      );
    });

    test('no text of the backend reaches the user', () async {
      for (final status in [400, 401, 403, 404, 409, 429, 500]) {
        expect(
          (await failureOf(status)).message,
          isNot(contains('internal detail')),
        );
      }
    });

    test('without a token of this user nothing is sent', () async {
      final t = build()..tokens.token = null;

      final result = await t.repository.createUser(newUser);

      expect((result as Failed<AdministeredUser>).failure, isA<AuthFailure>());
      expect(t.adapter.callCount, 0);
    });
  });
}
