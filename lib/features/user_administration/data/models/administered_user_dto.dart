import '../../../../core/network/api_exception.dart';
import '../../../auth/domain/entities/user_role.dart';
import '../../domain/entities/administered_user.dart';
import '../../domain/entities/user_list_request.dart';

/// Maps the accounts of `GET /auth/users`, `POST /auth/register` and
/// `PATCH /auth/users/:id`: the same five fields in the three.
///
/// Anything else in an answer is not even looked at. A backend older than its
/// Prompt 50 sent the token of the created account: it goes nowhere.
class AdministeredUserDto {
  const AdministeredUserDto._();

  /// Throws [MalformedResponseApiException] when the shape is not the
  /// documented one.
  static UserPage pageFromJson(Map<String, dynamic> json) {
    final items = json['items'];
    final page = json['page'];
    final limit = json['limit'];
    final total = json['total'];
    final totalPages = json['totalPages'];
    if (items is! List ||
        page is! int ||
        limit is! int ||
        total is! int ||
        totalPages is! int) {
      throw const MalformedResponseApiException();
    }
    return UserPage(
      items: items
          .map(
            (item) => item is Map
                ? fromJson(item)
                : throw const MalformedResponseApiException('items'),
          )
          .toList(growable: false),
      page: page,
      limit: limit,
      total: total,
      totalPages: totalPages,
    );
  }

  static AdministeredUser fromJson(Map<dynamic, dynamic> json) {
    final id = json['id'];
    final email = json['email'];
    final fullName = json['fullName'];
    final roles = json['roles'];
    final isActive = json['isActive'];
    if (id is! String || id.isEmpty) {
      throw const MalformedResponseApiException('id');
    }
    if (email is! String) throw const MalformedResponseApiException('email');
    if (fullName is! String) {
      throw const MalformedResponseApiException('fullName');
    }
    if (roles is! List || roles.any((role) => role is! String)) {
      throw const MalformedResponseApiException('roles');
    }
    if (isActive is! bool) {
      throw const MalformedResponseApiException('isActive');
    }
    return AdministeredUser(
      id: id,
      email: email,
      fullName: fullName,
      roles: roles
          .cast<String>()
          .map(UserRole.fromWire)
          .toList(growable: false),
      isActive: isActive,
    );
  }
}
