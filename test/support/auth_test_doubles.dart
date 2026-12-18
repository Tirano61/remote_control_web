import 'dart:async';

import 'package:remote_control_web/core/network/api_exception.dart';
import 'package:remote_control_web/features/auth/data/datasources/auth_remote_data_source.dart';
import 'package:remote_control_web/features/auth/domain/entities/authenticated_user.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_session.dart';
import 'package:remote_control_web/features/auth/domain/storage/user_token_storage.dart';

/// In-memory [UserTokenStorage], standing in for browser storage.
///
/// What another tab of the same browser profile does to it is written with
/// [signInFromAnotherTab] and [signOutFromAnotherTab].
class InMemoryUserTokenStorage implements UserTokenStorage {
  InMemoryUserTokenStorage([String? token]) {
    this.token = token;
  }

  StoredUserToken? stored;
  int saveCount = 0;
  int clearCount = 0;

  final StreamController<void> _changes = StreamController<void>.broadcast(
    sync: true,
  );

  /// The token alone. Written like this it stays with the owner it had: the same
  /// session, with another token.
  String? get token => stored?.token;

  set token(String? value) => stored = value == null
      ? null
      : StoredUserToken(token: value, userId: stored?.userId);

  /// Another tab of the same browser profile signed in as [session]'s user, or
  /// renewed its token.
  void signInFromAnotherTab(UserSession session) {
    stored = StoredUserToken(token: session.token, userId: session.user.id);
    announceChange();
  }

  void signOutFromAnotherTab() {
    stored = null;
    announceChange();
  }

  /// The `storage` event of the browser.
  void announceChange() => _changes.add(null);

  @override
  Stream<void> get externalChanges => _changes.stream;

  @override
  Future<StoredUserToken?> read() async => stored;

  @override
  Future<void> save(StoredUserToken value) async {
    stored = value;
    saveCount++;
  }

  @override
  Future<void> clear() async {
    stored = null;
    clearCount++;
  }
}

/// Scripted [AuthRemoteDataSource].
///
/// Each endpoint is given either a session to return or an exception to throw,
/// and records what it was called with.
class FakeAuthRemoteDataSource implements AuthRemoteDataSource {
  UserSession? loginResponse;
  Object? loginError;

  UserSession? checkStatusResponse;
  Object? checkStatusError;

  /// Replaces [checkStatusResponse] / [checkStatusError] after the first call,
  /// which is how the retry-after-network-error scenario is scripted.
  UserSession? checkStatusResponseAfterFirstCall;

  final List<({String email, String password})> loginCalls = [];
  final List<String> checkStatusTokens = [];

  /// Keeps `GET /auth/check-status` in flight until the test completes it.
  Future<void>? checkStatusGate;

  @override
  Future<UserSession> logIn({
    required String email,
    required String password,
  }) async {
    loginCalls.add((email: email, password: password));
    final error = loginError;
    if (error != null) throw error;
    return loginResponse!;
  }

  @override
  Future<UserSession> checkStatus({required String token}) async {
    checkStatusTokens.add(token);
    final gate = checkStatusGate;
    if (gate != null) await gate;
    final error = checkStatusError;
    if (error != null) {
      if (checkStatusResponseAfterFirstCall != null) {
        checkStatusError = null;
        checkStatusResponse = checkStatusResponseAfterFirstCall;
      }
      throw error;
    }
    return checkStatusResponse!;
  }
}

const ApiException unauthorized = HttpApiException(401);
const ApiException serverError = HttpApiException(500);
const ApiException serviceUnavailable = HttpApiException(503);
const ApiException forbidden = HttpApiException(403);
const ApiException networkDown = NetworkApiException();

AuthenticatedUser buildUser({
  String id = '550e8400-e29b-41d4-a716-446655440000',
  String email = 'admin@google.com',
  String fullName = 'Administrador',
  bool isActive = true,
  List<UserRole> roles = const [UserRole.admin],
}) => AuthenticatedUser(
  id: id,
  email: email,
  fullName: fullName,
  isActive: isActive,
  roles: roles,
);

UserSession buildSession({
  AuthenticatedUser? user,
  String token = 'header.payload.signature',
}) => UserSession(user: user ?? buildUser(), token: token);

final UserSession adminSession = buildSession(token: 'admin-jwt');

final UserSession technicianSession = buildSession(
  user: buildUser(
    id: '11111111-2222-3333-4444-555555555555',
    email: 'tecnico@example.com',
    fullName: 'Ana Torres',
    roles: const [UserRole.tecnico],
  ),
  token: 'tecnico-jwt',
);

final UserSession plainUserSession = buildSession(
  user: buildUser(
    id: '99999999-8888-7777-6666-555555555555',
    email: 'usuario@example.com',
    fullName: 'Usuario Sin Permisos',
    roles: const [UserRole.user],
  ),
  token: 'user-jwt',
);
