import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/user_administration/domain/entities/user_list_request.dart';
import 'package:remote_control_web/features/user_administration/domain/usecases/is_user_listed.dart';

import '../../../support/user_administration_test_doubles.dart';

/// After a deletion whose answer was lost, `GET /auth/users` says what happened.
void main() {
  final ana = buildAdministeredUser();
  late FakeUserAdministrationRepository users;
  late IsUserListed isListed;

  setUp(() {
    users = FakeUserAdministrationRepository();
    isListed = IsUserListed(repository: users);
  });

  test('looks for the email, on one page as large as the contract allows, '
      'whatever the list on screen is filtered by', () async {
    users.users = [ana];

    expect(await isListed(ana), const Success(true));
    expect(
      users.listRequests.single,
      UserListRequest(
        filters: UserFilters(search: 'ana@example.com'),
        page: 1,
        limit: 100,
      ),
    );
  });

  test('not listed any more: it was deleted', () async {
    users.users = [buildAdministeredUser(id: juanId, email: 'juan@x.com')];

    expect(await isListed(ana), const Success(false));
  });

  test('a new account with the same email is another account', () async {
    users.users = [buildAdministeredUser(id: createdUserId)];

    expect(await isListed(ana), const Success(false));
  });

  test('an email longer than a search is looked for by its start', () async {
    final long = buildAdministeredUser(email: '${'a' * 120}@example.com');
    users.users = [long];

    expect(await isListed(long), const Success(true));
    expect(users.listRequests.single.filters.search, 'a' * 100);
  });

  test(
    'more matches than one page and none of them is it: not known',
    () async {
      final long = buildAdministeredUser(email: '${'b' * 101}@example.com');
      users.users = [
        for (var i = 0; i < 101; i++)
          buildAdministeredUser(
            id: 'b0000000-0000-4000-8000-${'$i'.padLeft(12, '0')}',
            email: '${'b' * 100}$i@example.com',
            fullName: 'Cuenta ${'$i'.padLeft(3, '0')}',
          ),
      ];

      final result = await isListed(long);

      expect((result as Failed<bool>).failure, isA<UnexpectedFailure>());
    },
  );

  test('the list cannot be read: not known, and why', () async {
    users.listFailure = const TimeoutFailure();

    expect(await isListed(ana), const Failed<bool>(TimeoutFailure()));
  });
}
