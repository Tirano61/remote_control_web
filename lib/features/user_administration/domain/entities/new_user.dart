import '../../../auth/domain/entities/user_role.dart';

/// What was typed to create an account.
///
/// It carries a password, so it only exists while the request is made: it is
/// never part of a state, never stored, and [toString] does not show it.
class NewUser {
  const NewUser({
    required this.fullName,
    required this.email,
    required this.password,
    required this.roles,
  });

  final String fullName;
  final String email;
  final String password;
  final Set<UserRole> roles;

  @override
  String toString() =>
      'NewUser(roles: ${roles.toList().displayLabel}, password: <redacted>)';
}
