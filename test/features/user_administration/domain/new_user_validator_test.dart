import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/user_administration/domain/entities/administered_user.dart';
import 'package:remote_control_web/features/user_administration/domain/entities/new_user.dart';
import 'package:remote_control_web/features/user_administration/domain/usecases/create_user.dart';
import 'package:remote_control_web/features/user_administration/domain/validation/new_user_validator.dart';

import '../../../support/user_administration_test_doubles.dart';

void main() {
  const validator = NewUserValidator();

  // Each one was also given to the class-validator of the backend, which says
  // the same (WEB Prompt 40).
  group('what the backend accepts', () {
    for (final email in [
      'ana@example.com',
      'a@b.co',
      "o'brien@example.com",
      'ana+rc@example.com',
      'a/b=c@example.com',
      'josé@example.com',
      'ana@example.com.ar',
      'ana@example.xn--p1ai',
      '${'a' * 64}@example.com',
      'ana@${'b' * 63}.com',
      // Normalized before it is sent.
      '  Ana@Example.COM ',
    ]) {
      test('email $email', () => expect(validator.validateEmail(email), null));
    }

    for (final password in [
      'Abc123',
      'Abcdefg!',
      'Abc defg',
      'Abcdefñg',
      ' Abc123 ',
      '.Abc1234',
      'Aa1${'x' * 47}',
    ]) {
      test(
        'password "$password"',
        () => expect(validator.validatePassword(password), null),
      );
    }
  });

  group('what it refuses', () {
    for (final email in [
      '',
      'ana',
      'ana@example',
      'a@b.c',
      '@example.com',
      'ana@@example.com',
      'a..b@example.com',
      '.a@example.com',
      'ana torres@example.com',
      'ana@-example.com',
      'ana@ex_ample.com',
      'ana@example.c0m',
      'ana@127.0.0.1',
      '<ana@example.com>',
      '${'a' * 65}@example.com',
      'ana@${'b' * 64}.com',
    ]) {
      test(
        'email "$email"',
        () => expect(validator.validateEmail(email), isNotNull),
      );
    }

    for (final (password, reason) in [
      ('', 'Escribe una contraseña.'),
      ('Abc12', 'Mínimo 6 caracteres.'),
      ('Aa1${'x' * 48}', 'Máximo 50 caracteres.'),
      ('abc12345', 'Falta una mayúscula.'),
      ('ABC12345', 'Falta una minúscula.'),
      ('Abcdefgh', 'Falta un número o un símbolo.'),
      ('Abcdef_g', 'Falta un número o un símbolo.'),
    ]) {
      test(
        'password "$password"',
        () => expect(validator.validatePassword(password), reason),
      );
    }
  });

  test('name, confirmation and roles', () {
    expect(validator.validateFullName('   '), isNotNull);
    expect(validator.validateFullName('Ana'), isNull);
    expect(validator.validateConfirmation('', of: 'Abc123'), isNotNull);
    expect(validator.validateConfirmation('Abc124', of: 'Abc123'), isNotNull);
    expect(validator.validateConfirmation('Abc123', of: 'Abc123'), isNull);
    expect(validator.validateRoles(const {}), isNotNull);
    expect(validator.validateRoles({UserRole.tecnico}), isNull);
  });

  group('CreateUser', () {
    late FakeUserAdministrationRepository repository;

    setUp(() => repository = FakeUserAdministrationRepository());

    Future<Result<AdministeredUser>> create({
      String fullName = ' Ana Torres ',
      String email = ' Ana@Example.com ',
      String password = ' $secretPassword ',
      Set<UserRole>? roles,
    }) => CreateUser(repository: repository)(
      NewUser(
        fullName: fullName,
        email: email,
        password: password,
        roles: roles ?? {UserRole.tecnico},
      ),
    );

    test('sends name and email normalized, the password as typed', () async {
      expect(await create(), isA<Success<AdministeredUser>>());

      final sent = repository.created.single;
      expect(sent.fullName, 'Ana Torres');
      expect(sent.email, 'ana@example.com');
      expect(sent.password, ' $secretPassword ');
    });

    test('nothing invalid leaves', () async {
      for (final result in [
        await create(fullName: ' '),
        await create(email: 'ana'),
        await create(password: 'abc'),
        await create(roles: const {}),
      ]) {
        expect(
          (result as Failed<AdministeredUser>).failure,
          isA<ValidationFailure>(),
        );
      }
      expect(repository.created, isEmpty);
    });
  });

  test('the password is in no description', () {
    final user = NewUser(
      fullName: 'Ana',
      email: 'ana@example.com',
      password: secretPassword,
      roles: {UserRole.tecnico},
    );
    expect('$user', isNot(contains(secretPassword)));
  });
}
