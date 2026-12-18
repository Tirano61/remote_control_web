import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/user_administration/domain/entities/user_list_request.dart';
import 'package:remote_control_web/features/user_administration/domain/usecases/load_users.dart';
import 'package:remote_control_web/features/user_administration/presentation/bloc/user_list/user_list_cubit.dart';

import '../../../support/user_administration_test_doubles.dart';

void main() {
  late FakeUserAdministrationRepository backend;
  late UserListCubit cubit;

  setUp(() {
    backend = FakeUserAdministrationRepository([
      for (var i = 0; i < 45; i++)
        buildAdministeredUser(
          id: 'id-$i',
          fullName: 'Persona ${'$i'.padLeft(2, '0')}',
          email: 'p$i@example.com',
          roles: [i.isEven ? UserRole.tecnico : UserRole.admin],
          isActive: i % 5 != 0,
        ),
    ]);
  });

  /// Opens the list and lets [body] drive it. The cubit lives and dies inside the
  /// fake clock.
  void run(void Function(FakeAsync async) body) => fakeAsync((async) {
    cubit = UserListCubit(loadUsers: LoadUsers(repository: backend))..refresh();
    async.flushMicrotasks();
    body(async);
    cubit.close();
    async.flushMicrotasks();
  });

  test('pages are the backend\'s, and every change goes back to the first', () {
    run((async) {
      expect(cubit.state.result!.items, hasLength(20));
      expect(cubit.state.result!.total, 45);

      cubit.pageRequested(3);
      // The rows of page 1 are not those of page 3.
      expect(cubit.state.result, isNull);
      async.flushMicrotasks();
      expect(cubit.state.result!.items, hasLength(5));

      cubit.roleSelected(UserRole.tecnico);
      async.flushMicrotasks();
      expect(cubit.state.request.page, 1);
      expect(cubit.state.result!.total, 23);

      cubit.activitySelected(false);
      async.flushMicrotasks();
      expect(cubit.state.result!.total, 5);

      cubit.pageSizeChanged(50);
      async.flushMicrotasks();
      expect(backend.listRequests.last.limit, 50);

      // All combined, in one request each.
      expect(backend.listRequests, hasLength(5));
      expect(
        backend.listRequests.last.filters,
        UserFilters(role: UserRole.tecnico, isActive: false),
      );
    });
  });

  test('a word typed is one query, made when the typing stops', () {
    run((async) {
      for (final text in ['p', 'pe', 'per', 'pers', 'persona 1']) {
        cubit.searchChanged(text);
        async.elapse(const Duration(milliseconds: 100));
      }
      expect(cubit.state.searchText, 'persona 1');
      expect(backend.listRequests, hasLength(1));

      async.elapse(UserListCubit.defaultSearchDelay);
      expect(backend.listRequests, hasLength(2));
      expect(backend.listRequests.last.filters.search, 'persona 1');
      expect(cubit.state.result!.total, 10);

      // Only a space more: the same query.
      cubit.searchChanged('persona 1 ');
      async.elapse(UserListCubit.defaultSearchDelay);
      expect(backend.listRequests, hasLength(2));

      // Clearing it does not wait.
      cubit.searchChanged('');
      async.flushMicrotasks();
      expect(cubit.state.result!.total, 45);
    });
  });

  test('a filter picked while typing takes the text with it', () {
    run((async) {
      cubit
        ..searchChanged('persona 1')
        ..roleSelected(UserRole.admin);
      async
        ..flushMicrotasks()
        ..elapse(const Duration(seconds: 1));

      expect(backend.listRequests, hasLength(2));
      expect(
        backend.listRequests.last.filters,
        UserFilters(search: 'persona 1', role: UserRole.admin),
      );
    });
  });

  test('answers out of order: only the last question counts', () {
    run((async) {
      backend.holdLists = true;
      cubit.roleSelected(UserRole.admin);
      async.flushMicrotasks();
      cubit.roleSelected(UserRole.tecnico);
      async.flushMicrotasks();
      expect(backend.heldLists, hasLength(2));

      backend.heldLists[1].complete();
      async.flushMicrotasks();
      expect(cubit.state.result!.total, 23);

      backend.heldLists[0].complete();
      async.flushMicrotasks();
      expect(cubit.state.request.filters.role, UserRole.tecnico);
      expect(cubit.state.result!.total, 23);
    });
  });

  test('a late failure does not cover a newer answer either', () {
    run((async) {
      backend
        ..holdLists = true
        ..listFailure = const ServerFailure();
      cubit.refresh();
      async.flushMicrotasks();
      backend.listFailure = null;
      cubit.refresh();
      async.flushMicrotasks();
      backend.heldLists[1].complete();
      backend.heldLists[0].complete();
      async.flushMicrotasks();

      expect(cubit.state.failure, isNull);
      expect(cubit.state.status, UserListStatus.loaded);
    });
  });

  test('a refresh keeps the rows, also when it fails', () {
    run((async) {
      final rows = cubit.state.result;
      backend.listFailure = const NetworkFailure();
      cubit.refresh();
      expect(cubit.state.isRefreshing, isTrue);
      expect(cubit.state.result, rows);
      async.flushMicrotasks();
      expect(cubit.state.result, rows);
      expect(cubit.state.failure, isA<NetworkFailure>());

      // Another query has no rows to keep.
      cubit.roleSelected(UserRole.admin);
      async.flushMicrotasks();
      expect(cubit.state.result, isNull);
      expect(cubit.state.status, UserListStatus.failure);

      backend.listFailure = null;
      cubit.refresh();
      async.flushMicrotasks();
      expect(cubit.state.failure, isNull);
      expect(cubit.state.result!.total, 22);
    });
  });

  test('a page that stopped existing gives way to the last one', () {
    run((async) {
      cubit.pageRequested(3);
      async.flushMicrotasks();
      backend.users = backend.users.take(21).toList();

      cubit.refresh();
      async.flushMicrotasks();

      expect(cubit.state.request.page, 2);
      expect(cubit.state.result!.items, hasLength(1));
    });
  });

  test('showOnly looks among everybody, whatever was filtered', () {
    run((async) {
      cubit
        ..roleSelected(UserRole.admin)
        ..activitySelected(false)
        ..showOnly('p4@example.com');
      async.flushMicrotasks();

      expect(cubit.state.searchText, 'p4@example.com');
      expect(cubit.state.result!.items.single.id, 'id-4');
    });
  });

  test('once closed nothing is kept, applied nor asked for', () {
    run((async) {
      backend.holdLists = true;
      cubit.refresh();
      async.flushMicrotasks();
      cubit.searchChanged('algo');
      cubit.close();
      backend.heldLists.single.complete();
      async.elapse(const Duration(seconds: 2));
      cubit.refresh();
      async.flushMicrotasks();

      expect(cubit.state, const UserListState());
      expect(backend.listRequests, hasLength(2));
    });
  });
}
