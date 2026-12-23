import 'dart:async';

import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/user_administration/domain/entities/administered_user.dart';
import 'package:remote_control_web/features/user_administration/domain/entities/new_user.dart';
import 'package:remote_control_web/features/user_administration/domain/entities/user_list_request.dart';
import 'package:remote_control_web/features/user_administration/domain/failures/user_administration_failures.dart';
import 'package:remote_control_web/features/user_administration/domain/repositories/user_administration_repository.dart';

/// Made up: no real person nor password.
const String anaId = 'a0000000-0000-4000-8000-000000000001';
const String juanId = 'a0000000-0000-4000-8000-000000000002';
const String createdUserId = 'a0000000-0000-4000-8000-0000000000ff';
const String secretPassword = 'Secreta-2026';

AdministeredUser buildAdministeredUser({
  String id = anaId,
  String email = 'ana@example.com',
  String fullName = 'Ana Torres',
  List<UserRole> roles = const [UserRole.tecnico],
  bool isActive = true,
}) => AdministeredUser(
  id: id,
  email: email,
  fullName: fullName,
  roles: roles,
  isActive: isActive,
);

/// [UserAdministrationRepository] that behaves like the backend: it filters,
/// sorts and paginates [users], refuses a repeated email, and a change that
/// succeeds is what the next page shows.
class FakeUserAdministrationRepository implements UserAdministrationRepository {
  FakeUserAdministrationRepository([this.users = const []]);

  List<AdministeredUser> users;

  /// Answered instead of doing anything, until they are set back to `null`.
  Failure? listFailure;
  Failure? changeFailure;

  /// The change is applied, but [changeFailure] is answered all the same: the
  /// answer of the backend was lost.
  bool isAnswerLost = false;

  /// Keeps the changes in flight until it completes.
  Future<void>? changeGate;

  /// When `true`, every list waits in [heldLists] until it is completed, in any
  /// order. It is answered with what there was when it was asked.
  bool holdLists = false;
  final List<Completer<void>> heldLists = [];

  final List<UserListRequest> listRequests = [];
  final List<NewUser> created = [];
  final List<({String id, bool isActive})> accessChanges = [];
  final List<({String id, String newPassword, bool isOwnAccount})>
  passwordChanges = [];
  final List<String> deletions = [];

  int get changeCount =>
      created.length +
      accessChanges.length +
      passwordChanges.length +
      deletions.length;

  @override
  Future<Result<UserPage>> loadUsers(UserListRequest request) async {
    listRequests.add(request);
    final failure = listFailure;
    final page = _pageOf(request);
    if (holdLists) {
      final gate = Completer<void>();
      heldLists.add(gate);
      await gate.future;
    }
    return failure == null ? Success(page) : Failed(failure);
  }

  UserPage _pageOf(UserListRequest request) {
    final UserFilters(:search, :role, :isActive) = request.filters;
    final text = search.toLowerCase();
    final matching =
        users
            .where(
              (user) =>
                  (role == null || user.roles.contains(role)) &&
                  (isActive == null || user.isActive == isActive) &&
                  (user.fullName.toLowerCase().contains(text) ||
                      user.email.contains(text)),
            )
            .toList()
          ..sort((a, b) => a.fullName.compareTo(b.fullName));
    final limit = request.limit;
    return UserPage(
      items: matching
          .skip((request.page - 1) * limit)
          .take(limit)
          .toList(growable: false),
      page: request.page,
      limit: limit,
      total: matching.length,
      totalPages: (matching.length / limit).ceil(),
    );
  }

  @override
  Future<Result<AdministeredUser>> createUser(NewUser user) {
    created.add(user);
    return _answer(() {
      if (users.any((existing) => existing.email == user.email)) {
        return const Failed(UserEmailTakenFailure());
      }
      final account = buildAdministeredUser(
        id: createdUserId,
        email: user.email,
        fullName: user.fullName,
        roles: user.roles.toList(),
      );
      users = [...users, account];
      return Success(account);
    });
  }

  @override
  Future<Result<AdministeredUser>> setUserActive({
    required String id,
    required bool isActive,
  }) {
    accessChanges.add((id: id, isActive: isActive));
    return _answer(() {
      final user = users.firstWhere((user) => user.id == id);
      final changed = buildAdministeredUser(
        id: user.id,
        email: user.email,
        fullName: user.fullName,
        roles: user.roles,
        isActive: isActive,
      );
      users = [for (final user in users) user.id == id ? changed : user];
      return Success(changed);
    });
  }

  @override
  Future<Result<void>> changeUserPassword({
    required String id,
    required String newPassword,
    required bool isOwnAccount,
  }) {
    passwordChanges.add((
      id: id,
      newPassword: newPassword,
      isOwnAccount: isOwnAccount,
    ));
    // Nothing of the account changes: the backend answers the same one.
    return _answer<void>(() => const Success<void>(null));
  }

  /// Like the backend: a logical deletion, after which the account is never
  /// listed again, and `404 USER_NOT_FOUND` to any later one.
  @override
  Future<Result<void>> deleteUser({required String id}) {
    deletions.add(id);
    return _answer<void>(() {
      if (!users.any((user) => user.id == id)) {
        return const Failed(kUserAlreadyDeleted);
      }
      users = [
        for (final user in users)
          if (user.id != id) user,
      ];
      return const Success<void>(null);
    });
  }

  Future<Result<T>> _answer<T>(Result<T> Function() apply) async {
    final failure = changeFailure;
    final gate = changeGate;
    if (gate != null) await gate;
    if (failure == null) return apply();
    if (isAnswerLost) apply();
    return Failed(failure);
  }
}
