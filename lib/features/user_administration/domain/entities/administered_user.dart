import 'package:equatable/equatable.dart';

import '../../../auth/domain/entities/user_role.dart';

/// An account, as the administrative endpoints show it: exactly these five
/// fields, never a credential.
///
/// Apart from `AuthenticatedUser`, who is the person using this console.
class AdministeredUser extends Equatable {
  const AdministeredUser({
    required this.id,
    required this.email,
    required this.fullName,
    required this.roles,
    required this.isActive,
  });

  final String id;
  final String email;
  final String fullName;
  final List<UserRole> roles;

  /// `false`: the backend refuses every access of the account.
  final bool isActive;

  @override
  List<Object?> get props => [id, email, fullName, roles, isActive];

  @override
  String toString() =>
      'AdministeredUser(id: $id, roles: ${roles.displayLabel}, '
      'isActive: $isActive)';
}
