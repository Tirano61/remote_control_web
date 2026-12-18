import '../../../auth/domain/entities/user_role.dart';

/// The rules `POST /auth/register` applies (`docs/backend/ENDPOINTS.md`), checked
/// before the request so that the form can say which one fails: the backend only
/// answers `400`. It stays the authority.
///
/// The only address the backend takes and this refuses is one with a quoted local
/// part (`"ana"@example.com`).
class NewUserValidator {
  const NewUserValidator();

  static const int minPasswordLength = 6;
  static const int maxPasswordLength = 50;

  /// What the password needs, in one line.
  static const String passwordRules =
      'De $minPasswordLength a $maxPasswordLength caracteres, con una '
      'mayúscula, una minúscula y un número o un símbolo.';

  /// The very expression of the backend. The other checks are there to explain;
  /// this one decides.
  static final RegExp _passwordPattern = RegExp(
    r'^(?![\s\S]{51})[\s\S]*?(?:(?=.*\d)|(?=.*\W+))(?![.\n])(?=.*[A-Z])(?=.*[a-z]).*$',
  );

  static final RegExp _localPart = RegExp(
    r"^[a-z\d!#$%&'*+\-/=?^_`{|}~\u00A1-\uD7FF\uF900-\uFDCF\uFDF0-\uFFEF]+$",
  );
  static final RegExp _domainLabel = RegExp(
    r'^(?!-)[a-z\d\u00A1-\uFFFF-]{1,63}(?<!-)$',
  );
  static final RegExp _topLevelDomain = RegExp(
    r'^([a-z\u00A1-\uFFFF]{2,}|xn[a-z\d-]{2,})$',
  );

  /// The email as the backend stores it: without spaces around, in lower case.
  static String normalizeEmail(String email) => email.trim().toLowerCase();

  static String normalizeFullName(String fullName) => fullName.trim();

  String? validateFullName(String? fullName) =>
      normalizeFullName(fullName ?? '').isEmpty
      ? 'Escribe el nombre completo.'
      : null;

  String? validateEmail(String? email) {
    final value = normalizeEmail(email ?? '');
    if (value.isEmpty) return 'Escribe el correo electrónico.';
    return _isEmail(value) ? null : 'El correo electrónico no es válido.';
  }

  String? validatePassword(String? password) {
    final value = password ?? '';
    if (value.isEmpty) return 'Escribe una contraseña.';
    if (value.runes.length < minPasswordLength) {
      return 'Mínimo $minPasswordLength caracteres.';
    }
    if (value.length > maxPasswordLength) {
      return 'Máximo $maxPasswordLength caracteres.';
    }
    if (!value.contains(RegExp('[A-Z]'))) return 'Falta una mayúscula.';
    if (!value.contains(RegExp('[a-z]'))) return 'Falta una minúscula.';
    if (!value.contains(RegExp(r'[\d\W]'))) {
      return 'Falta un número o un símbolo.';
    }
    return _passwordPattern.hasMatch(value)
        ? null
        : 'El servidor no acepta esta contraseña. Usa otra.';
  }

  String? validateConfirmation(String? confirmation, {required String of}) {
    if ((confirmation ?? '').isEmpty) return 'Repite la contraseña.';
    return confirmation == of ? null : 'Las contraseñas no coinciden.';
  }

  /// The backend takes any non-empty set. Without roles it would create an
  /// account that can do nothing.
  String? validateRoles(Set<UserRole> roles) =>
      roles.isEmpty ? 'Elige al menos un rol.' : null;

  static bool _isEmail(String value) {
    final at = value.lastIndexOf('@');
    if (at < 1) return false;
    final local = value.substring(0, at);
    final domain = value.substring(at + 1);
    if (local.length > 64 || domain.length > 254) return false;
    final labels = domain.split('.');
    return local.split('.').every(_localPart.hasMatch) &&
        labels.length > 1 &&
        labels.every(_domainLabel.hasMatch) &&
        _topLevelDomain.hasMatch(labels.last);
  }
}
