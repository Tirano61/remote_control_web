import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/user_administration/domain/usecases/change_user_password.dart';
import 'package:remote_control_web/features/user_administration/domain/validation/new_user_validator.dart';
import 'package:remote_control_web/features/user_administration/domain/validation/password_rules.dart';

import '../../../support/user_administration_test_doubles.dart';

/// WEB Prompt 43: the rules of `PATCH /auth/users/:id/password` — those of the
/// registration with a minimum of 10 — and the use case that applies them.
void main() {
  const rules = PasswordRules.administrativeChange;

  // Each one was also given to the ChangeUserPasswordDto of the backend, which
  // says the same (`tool/user_administration/password_rules_check.js`).
  group('what the backend accepts', () {
    for (final password in [
      'Abcdefgh12',
      'Abcdefghi!',
      'Abc defghi',
      'Abcdefghñi',
      ' Abc12345 ',
      '.Abcd12345',
      'Aa1${'x' * 47}',
      'NuevaClave2026',
    ]) {
      test('"$password"', () => expect(rules.validate(password), isNull));
    }
  });

  group('what it refuses', () {
    for (final (password, reason) in [
      ('', 'Escribe una contraseña.'),
      (null, 'Escribe una contraseña.'),
      // Enough for a new account, not for a change.
      ('Abcdef123', 'Mínimo 10 caracteres.'),
      ('Abc12', 'Mínimo 10 caracteres.'),
      ('Aa1${'x' * 48}', 'Máximo 50 caracteres.'),
      ('abcdefgh12', 'Falta una mayúscula.'),
      ('ABCDEFGH12', 'Falta una minúscula.'),
      ('Abcdefghij', 'Falta un número o un símbolo.'),
      ('Abcdefgh_ij', 'Falta un número o un símbolo.'),
    ]) {
      test('"$password"', () => expect(rules.validate(password), reason));
    }
  });

  test('the registration keeps its own minimum', () {
    const validator = NewUserValidator();

    expect(validator.validatePassword('Abc123'), isNull);
    expect(validator.validatePassword('Abc12'), 'Mínimo 6 caracteres.');
    expect(PasswordRules.registration.validate('Abc123'), isNull);
    expect(rules.validate('Abc123'), 'Mínimo 10 caracteres.');
    expect(NewUserValidator.passwordRules, PasswordRules.registration.summary);
  });

  test('the confirmation has to be the same, character by character', () {
    expect(rules.validateConfirmation('', of: 'Abcdefgh12'), isNotNull);
    expect(
      rules.validateConfirmation('Abcdefgh12 ', of: 'Abcdefgh12'),
      'Las contraseñas no coinciden.',
    );
    expect(rules.validateConfirmation('Abcdefgh12', of: 'Abcdefgh12'), isNull);
  });

  test('each requirement is ticked off on its own', () {
    List<bool> met(String password) => [
      for (final requirement in rules.requirementsOf(password))
        requirement.isMet,
    ];

    expect(
      [for (final requirement in rules.requirementsOf('')) requirement.label],
      [
        'Entre 10 y 50 caracteres',
        'Una mayúscula',
        'Una minúscula',
        'Un número o un símbolo',
      ],
    );
    expect(met(''), [false, false, false, false]);
    expect(met('abc'), [false, false, true, false]);
    expect(met('Abc1'), [false, true, true, true]);
    expect(met('Abcdefgh12'), [true, true, true, true]);
    expect(met('Aa1${'x' * 48}'), [false, true, true, true]);
  });

  group('ChangeUserPassword', () {
    late FakeUserAdministrationRepository repository;
    late ChangeUserPassword change;

    setUp(() {
      repository = FakeUserAdministrationRepository([buildAdministeredUser()]);
      change = ChangeUserPassword(repository: repository);
    });

    test('a valid password goes as typed, for that account', () async {
      final result = await change(
        buildAdministeredUser(),
        newPassword: ' Abcdefgh12 ',
        isOwnAccount: true,
      );

      expect(result, const Success<void>(null));
      expect(repository.passwordChanges.single, (
        id: anaId,
        newPassword: ' Abcdefgh12 ',
        isOwnAccount: true,
      ));
    });

    test('an invalid one never reaches the backend', () async {
      final result = await change(
        buildAdministeredUser(),
        newPassword: 'Abcdef123',
        isOwnAccount: false,
      );

      expect(
        (result as Failed<void>).failure,
        const ValidationFailure('Mínimo 10 caracteres.'),
      );
      expect(repository.changeCount, 0);
    });
  });
}
