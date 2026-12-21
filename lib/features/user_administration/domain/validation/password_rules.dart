/// The password rules of the backend (`docs/backend/ENDPOINTS.md`), checked
/// before a request so that a form can say which one fails: the backend only
/// answers `400`. It stays the authority.
///
/// The pattern is the same everywhere. Only the minimum length depends on the
/// endpoint: [registration] for `POST /auth/register` (and `POST /auth/login`),
/// [administrativeChange] for `PATCH /auth/users/:id/password`. A password the
/// latter accepts always satisfies the former, so the account can sign in with
/// it.
class PasswordRules {
  const PasswordRules._(this.minLength);

  static const int registrationMinLength = 6;
  static const int administrativeChangeMinLength = 10;

  /// `POST /auth/register`: 6 to 50 characters.
  static const PasswordRules registration = PasswordRules._(
    registrationMinLength,
  );

  /// `PATCH /auth/users/:id/password`: 10 to 50 characters.
  static const PasswordRules administrativeChange = PasswordRules._(
    administrativeChangeMinLength,
  );

  static const int maxLength = 50;

  final int minLength;

  /// The very expression of the backend. The other checks are there to explain;
  /// this one decides.
  static final RegExp _pattern = RegExp(
    r'^(?![\s\S]{51})[\s\S]*?(?:(?=.*\d)|(?=.*\W+))(?![.\n])(?=.*[A-Z])(?=.*[a-z]).*$',
  );
  static final RegExp _upperCase = RegExp('[A-Z]');
  static final RegExp _lowerCase = RegExp('[a-z]');
  static final RegExp _digitOrSymbol = RegExp(r'[\d\W]');

  /// What the password needs, in one line.
  String get summary =>
      'De $minLength a $maxLength caracteres, con una mayúscula, una '
      'minúscula y un número o un símbolo.';

  /// Each rule, and whether [password] meets it. For a list that is ticked off
  /// while the password is typed; [validate] is what decides.
  List<PasswordRequirement> requirementsOf(String password) => [
    PasswordRequirement(
      'Entre $minLength y $maxLength caracteres',
      isMet: _hasValidLength(password),
    ),
    PasswordRequirement('Una mayúscula', isMet: password.contains(_upperCase)),
    PasswordRequirement('Una minúscula', isMet: password.contains(_lowerCase)),
    PasswordRequirement(
      'Un número o un símbolo',
      isMet: password.contains(_digitOrSymbol),
    ),
  ];

  /// `null` when the backend would take [password]; otherwise the first rule it
  /// breaks.
  String? validate(String? password) {
    final value = password ?? '';
    if (value.isEmpty) return 'Escribe una contraseña.';
    if (value.runes.length < minLength) return 'Mínimo $minLength caracteres.';
    if (value.length > maxLength) return 'Máximo $maxLength caracteres.';
    if (!value.contains(_upperCase)) return 'Falta una mayúscula.';
    if (!value.contains(_lowerCase)) return 'Falta una minúscula.';
    if (!value.contains(_digitOrSymbol)) return 'Falta un número o un símbolo.';
    return _pattern.hasMatch(value)
        ? null
        : 'El servidor no acepta esta contraseña. Usa otra.';
  }

  /// The repetition of a password, as typed in a second field.
  String? validateConfirmation(String? confirmation, {required String of}) {
    if ((confirmation ?? '').isEmpty) return 'Repite la contraseña.';
    return confirmation == of ? null : 'Las contraseñas no coinciden.';
  }

  bool _hasValidLength(String password) =>
      password.runes.length >= minLength && password.length <= maxLength;
}

/// One rule of [PasswordRules], and whether a password meets it.
class PasswordRequirement {
  const PasswordRequirement(this.label, {required this.isMet});

  final String label;
  final bool isMet;
}
