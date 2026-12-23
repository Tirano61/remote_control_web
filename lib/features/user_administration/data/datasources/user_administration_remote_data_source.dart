import '../../../../core/network/api_client.dart';
import '../../domain/entities/administered_user.dart';
import '../../domain/entities/new_user.dart';
import '../../domain/entities/user_list_request.dart';
import '../models/administered_user_dto.dart';

/// The administrative endpoints of "Authentication — Web"
/// (`docs/backend/ENDPOINTS.md`).
///
/// The backend refuses a query or a body with anything it does not document, so
/// nothing else is ever sent.
abstract interface class UserAdministrationRemoteDataSource {
  /// `GET /auth/users`.
  Future<UserPage> fetchUsers({
    required UserListRequest request,
    required String token,
  });

  /// `POST /auth/register` — answers `201` with the account, and no token.
  Future<AdministeredUser> register({
    required NewUser user,
    required String token,
  });

  /// `PATCH /auth/users/:id` with `isActive`, the only thing it changes.
  Future<AdministeredUser> setActive({
    required String id,
    required bool isActive,
    required String token,
  });

  /// `PATCH /auth/users/:id/password` with `newPassword`, the only property it
  /// takes: neither the previous password of the account nor the
  /// administrator's. Answers `204` with no body.
  Future<void> changePassword({
    required String id,
    required String newPassword,
    required String token,
  });

  /// `DELETE /auth/users/:id` — no body: the administrator who deletes is the
  /// owner of the token. Answers `204` with no body.
  Future<void> deleteUser({required String id, required String token});
}

class UserAdministrationRemoteDataSourceImpl
    implements UserAdministrationRemoteDataSource {
  const UserAdministrationRemoteDataSourceImpl({required ApiClient apiClient})
    : _apiClient = apiClient;

  static const String registerPath = '/auth/register';
  static const String usersPath = '/auth/users';
  static String userPath(String id) => '$usersPath/$id';
  static String passwordPath(String id) => '${userPath(id)}/password';

  final ApiClient _apiClient;

  /// Absent filters are left out: an empty one is a `400`.
  static Map<String, String> queryOf(UserListRequest request) {
    final UserFilters(:search, :role, :isActive) = request.filters;
    return {
      'page': '${request.page}',
      'limit': '${request.limit}',
      if (role != null) 'role': role.wireValue,
      if (isActive != null) 'isActive': '$isActive',
      if (search.isNotEmpty) 'search': search,
    };
  }

  @override
  Future<UserPage> fetchUsers({
    required UserListRequest request,
    required String token,
  }) async {
    final response = await _apiClient.get(
      usersPath,
      bearerToken: token,
      queryParameters: queryOf(request),
    );
    return AdministeredUserDto.pageFromJson(response.data);
  }

  @override
  Future<AdministeredUser> register({
    required NewUser user,
    required String token,
  }) async {
    final response = await _apiClient.post(
      registerPath,
      body: {
        'email': user.email,
        'password': user.password,
        'fullName': user.fullName,
        'roles': [for (final role in user.roles) role.wireValue],
      },
      bearerToken: token,
    );
    return AdministeredUserDto.fromJson(response.data);
  }

  @override
  Future<AdministeredUser> setActive({
    required String id,
    required bool isActive,
    required String token,
  }) async {
    final response = await _apiClient.patch(
      userPath(id),
      body: {'isActive': isActive},
      bearerToken: token,
    );
    return AdministeredUserDto.fromJson(response.data);
  }

  @override
  Future<void> changePassword({
    required String id,
    required String newPassword,
    required String token,
  }) async {
    // A `204` has no body, and nothing of a body would be read: the answer
    // carries no account, no token and no password.
    await _apiClient.patch(
      passwordPath(id),
      body: {'newPassword': newPassword},
      bearerToken: token,
    );
  }

  @override
  Future<void> deleteUser({required String id, required String token}) async {
    // A `204` has no body, and nothing of a body would be read.
    await _apiClient.delete(userPath(id), bearerToken: token);
  }
}
