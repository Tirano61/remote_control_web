import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/app/console/administration/user_administration_launcher.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/presentation/bloc/user_session/user_session_bloc.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/user_administration/domain/failures/user_administration_failures.dart';

import '../../../support/administration_console_harness.dart';
import '../../../support/auth_test_doubles.dart';
import '../../../support/console_test_doubles.dart';
import '../../../support/remote_session_test_doubles.dart';
import '../../../support/user_administration_test_doubles.dart';
import '../../../support/user_form_driver.dart';

/// WEB Prompt 43: CAMBIAR CONTRASEÑA in the administration of accounts, as an
/// administrator uses it, against fakes. The letters are the scenarios of the
/// prompt.
void main() {
  const newPassword = 'NuevaClave-2026';
  const otherAdminId = 'a0000000-0000-4000-8000-0000000000ad';

  late AdministrationConsole console;

  setUp(() {
    console = AdministrationConsole();
    console.users.users = [
      ...console.users.users,
      buildAdministeredUser(
        id: otherAdminId,
        fullName: 'Otra Admin',
        email: 'otra@example.com',
        roles: const [UserRole.admin],
      ),
    ];
  });
  tearDown(() => console.dispose());

  Future<void> openPassword(
    WidgetTester tester,
    String id, {
    Size size = const Size(1600, 1300),
  }) async {
    await console.openUsers(tester, size: size);
    await console.tap(tester, 'user_admin_password_$id');
    expect(byKey('user_password_dialog'), findsOneWidget);
  }

  Future<void> fill(
    WidgetTester tester, {
    String password = newPassword,
    String? confirmation,
  }) async {
    await tester.enterText(byKey('user_password_new'), password);
    await tester.pump();
    await tester.enterText(
      byKey('user_password_confirmation'),
      confirmation ?? password,
    );
    await tester.pump();
  }

  EditableText field(WidgetTester tester, String key) =>
      tester.widget<EditableText>(
        find.descendant(of: byKey(key), matching: find.byType(EditableText)),
      );

  Finder inError(String text) => find.descendant(
    of: byKey('user_password_error'),
    matching: find.textContaining(text),
  );

  /// Nothing of the dialog, nor of the password, is left anywhere.
  void expectNoPassword(WidgetTester tester) {
    expect(byKey('user_password_dialog'), findsNothing);
    expect(find.text(newPassword, skipOffstage: false), findsNothing);
    expect(console.storage.token, isNot(contains(newPassword)));
    expect(tester.takeException(), isNull);
  }

  group('the action', () {
    testWidgets('every account has it, the own one too, which still cannot be '
        'deactivated', (tester) async {
      await console.openUsers(tester);

      for (final id in [technicianId, anaId, juanId, otherAdminId]) {
        expect(inUserRow(id, 'CAMBIAR CONTRASEÑA'), findsOneWidget);
      }
      expect(inUserRow(technicianId, 'Tu cuenta'), findsOneWidget);
      expect(
        find.descendant(
          of: userRow(technicianId),
          matching: find.byType(OutlinedButton),
        ),
        findsNothing,
      );
      expect(inUserRow(anaId, 'DESACTIVAR'), findsOneWidget);
      expect(inUserRow(juanId, 'ACTIVAR'), findsOneWidget);
    });

    testWidgets('E. a technician has no administration, so no action', (
      tester,
    ) async {
      console.auth.checkStatusResponse = sessionWith(const [UserRole.tecnico]);
      await console.pump(tester);

      expect(byKey('console_nav_administration'), findsNothing);
      expect(
        find.text('CAMBIAR CONTRASEÑA', skipOffstage: false),
        findsNothing,
      );
      expect(console.users.changeCount, 0);
    });
  });

  group('the dialog', () {
    testWidgets('says whose password it is, hides both fields, and asks for '
        'nothing else', (tester) async {
      await openPassword(tester, anaId);

      expect(
        tester.widget<Text>(byKey('user_password_full_name')).data,
        'Ana Torres',
      );
      expect(
        tester.widget<Text>(byKey('user_password_email')).data,
        contains('ana@example.com'),
      );
      expect(field(tester, 'user_password_new').obscureText, isTrue);
      expect(field(tester, 'user_password_confirmation').obscureText, isTrue);
      // Two fields: neither the previous password nor the administrator's.
      expect(
        find.descendant(
          of: byKey('user_password_dialog'),
          matching: find.byType(TextField),
        ),
        findsNWidgets(2),
      );
      for (final rule in [
        'Entre 10 y 50 caracteres',
        'Una mayúscula',
        'Una minúscula',
        'Un número o un símbolo',
      ]) {
        expect(find.text(rule), findsOneWidget);
      }
      expect(byKey('user_password_own_warning'), findsNothing);
    });

    testWidgets('each field is shown and hidden on its own', (tester) async {
      await openPassword(tester, anaId);

      await console.tap(tester, 'user_password_new_visibility');
      expect(field(tester, 'user_password_new').obscureText, isFalse);
      expect(field(tester, 'user_password_confirmation').obscureText, isTrue);

      await console.tap(tester, 'user_password_confirmation_visibility');
      await console.tap(tester, 'user_password_new_visibility');
      expect(field(tester, 'user_password_new').obscureText, isTrue);
      expect(field(tester, 'user_password_confirmation').obscureText, isFalse);
    });

    testWidgets('the requirements are ticked off while typing', (tester) async {
      await openPassword(tester, anaId);
      final semantics = tester.ensureSemantics();

      await tester.enterText(byKey('user_password_new'), 'abc');
      await tester.pump();
      expect(find.bySemanticsLabel('Una minúscula: cumplido'), findsOneWidget);
      expect(find.bySemanticsLabel('Una mayúscula: pendiente'), findsOneWidget);

      await tester.enterText(byKey('user_password_new'), newPassword);
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp(r': pendiente$')), findsNothing);
      semantics.dispose();
    });
  });

  group('success', () {
    testWidgets('A. a technician: once, only the new password, and the '
        'administrator stays signed in', (tester) async {
      await openPassword(tester, anaId);
      final token = console.storage.stored;
      final asked = console.auth.checkStatusTokens.length;

      await fill(tester);
      await console.tap(tester, 'user_password_submit');

      expect(console.users.passwordChanges.single, (
        id: anaId,
        newPassword: newPassword,
        isOwnAccount: false,
      ));
      expect(
        find.text(
          'Se cambió la contraseña de Ana Torres (ana@example.com). Sus '
          'sesiones abiertas se cerraron.',
        ),
        findsOneWidget,
      );
      expectNoPassword(tester);
      expect(find.byType(LoginPage), findsNothing);
      expect(console.storage.stored, token);
      expect(console.auth.checkStatusTokens, hasLength(asked));
      expect(console.auth.loginCalls, isEmpty);
      expect(inUserRow(anaId, 'ACTIVA'), findsOneWidget);
    });

    testWidgets('B. another administrator', (tester) async {
      await openPassword(tester, otherAdminId);
      expect(byKey('user_password_own_warning'), findsNothing);
      await fill(tester);
      await console.tap(tester, 'user_password_submit');

      expect(console.users.passwordChanges.single.id, otherAdminId);
      expect(console.users.passwordChanges.single.isOwnAccount, isFalse);
      expect(find.byType(LoginPage), findsNothing);
      expectNoPassword(tester);
    });

    testWidgets('C. the own account: warned before, signed out after, with '
        'the reason and without signing in again', (tester) async {
      await openPassword(tester, technicianId);
      expect(byKey('user_password_own_warning'), findsOneWidget);
      expect(
        tester.widget<Text>(byKey('user_password_account_note')).data,
        'Tu cuenta',
      );
      final asked = console.auth.checkStatusTokens.length;

      await fill(tester);
      await console.tap(tester, 'user_password_submit');

      expect(console.users.passwordChanges.single, (
        id: technicianId,
        newPassword: newPassword,
        isOwnAccount: true,
      ));
      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.textContaining(kOwnPasswordChangedNotice), findsOneWidget);
      expect(console.storage.stored, isNull);
      // Nothing asked, and no attempt to sign in with the new password.
      expect(console.auth.checkStatusTokens, hasLength(asked));
      expect(console.auth.loginCalls, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
      expectNoPassword(tester);
      expect(console.realtime.disconnectCount, greaterThan(0));
    });

    testWidgets('D. an inactive account stays inactive', (tester) async {
      await openPassword(tester, juanId);
      expect(
        tester.widget<Text>(byKey('user_password_account_note')).data,
        'Cuenta inactiva',
      );
      expect(find.textContaining('La cuenta sigue inactiva'), findsOneWidget);

      await fill(tester);
      await console.tap(tester, 'user_password_submit');

      expect(console.users.passwordChanges.single.id, juanId);
      expect(inUserRow(juanId, 'INACTIVA'), findsOneWidget);
    });

    testWidgets('I. a 204 is all it takes: no account comes back with it', (
      tester,
    ) async {
      await openPassword(tester, anaId);
      final reads = console.users.listRequests.length;
      await fill(tester);
      await console.tap(tester, 'user_password_submit');

      // Nothing in the list changes, so it is not read again.
      expect(console.users.listRequests, hasLength(reads));
      expect(byKey('user_password_dialog'), findsNothing);
    });
  });

  group('the form', () {
    testWidgets('F. an invalid password is not sent, and says why', (
      tester,
    ) async {
      await openPassword(tester, anaId);
      await fill(tester, password: 'Abcdef123');
      await console.tap(tester, 'user_password_submit');

      expect(find.text('Mínimo 10 caracteres.'), findsOneWidget);
      expect(console.users.changeCount, 0);
      expect(byKey('user_password_dialog'), findsOneWidget);

      await fill(tester, password: 'abcdefgh12');
      await console.tap(tester, 'user_password_submit');
      expect(find.text('Falta una mayúscula.'), findsOneWidget);
      expect(console.users.changeCount, 0);
    });

    testWidgets('G. a different confirmation is not sent', (tester) async {
      await openPassword(tester, anaId);
      await fill(tester, confirmation: '$newPassword.');
      await console.tap(tester, 'user_password_submit');

      expect(find.text('Las contraseñas no coinciden.'), findsOneWidget);
      expect(console.users.changeCount, 0);
    });

    testWidgets('H. CANCELAR sends nothing, and the next time the fields are '
        'empty', (tester) async {
      await openPassword(tester, anaId);
      await fill(tester);
      await console.tap(tester, 'user_password_cancel');

      expect(console.users.changeCount, 0);
      expectNoPassword(tester);

      await console.tap(tester, 'user_admin_password_$anaId');
      expect(field(tester, 'user_password_new').controller.text, isEmpty);
      expect(
        field(tester, 'user_password_confirmation').controller.text,
        isEmpty,
      );
    });

    testWidgets('Q. a double click sends one request', (tester) async {
      await openPassword(tester, anaId);
      await fill(tester);
      final gate = Completer<void>();
      console.users.changeGate = gate.future;

      await tester.tap(byKey('user_password_submit'));
      await tester.pump();
      await tester.tap(byKey('user_password_submit'), warnIfMissed: false);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(isButtonEnabled(tester, 'user_password_submit'), isFalse);
      expect(isButtonEnabled(tester, 'user_password_cancel'), isFalse);
      // A stray Escape does not close it either while it is on its way.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await console.settle(tester);
      expect(byKey('user_password_dialog'), findsOneWidget);

      gate.complete();
      await console.settle(tester);
      expect(console.users.passwordChanges, hasLength(1));
      expect(byKey('user_password_dialog'), findsNothing);
    });
  });

  group('errors', () {
    Future<void> failWith(
      WidgetTester tester,
      Failure failure, {
      String id = anaId,
    }) async {
      await openPassword(tester, id);
      await fill(tester);
      console.users.changeFailure = failure;
      await console.tap(tester, 'user_password_submit');
    }

    testWidgets('J. 400 stays in the dialog, with what was typed', (
      tester,
    ) async {
      await failWith(
        tester,
        const ValidationFailure('El servidor rechazó la contraseña nueva.'),
      );

      expect(inError('El servidor rechazó la contraseña nueva.'), findsOne);
      expect(field(tester, 'user_password_new').controller.text, newPassword);
      expect(console.users.passwordChanges, hasLength(1));
    });

    testWidgets('K. 401 ends the session as everywhere', (tester) async {
      await failWith(tester, const AuthFailure());

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.textContaining(kSessionExpiredNotice), findsOneWidget);
      expectNoPassword(tester);
    });

    testWidgets('L. 403 says so, and asks who the user is now', (tester) async {
      await openPassword(tester, anaId);
      await fill(tester);
      final asked = console.auth.checkStatusTokens.length;
      console.users.changeFailure = const ForbiddenFailure(
        'El servidor no te autoriza a administrar usuarios.',
      );
      await console.tap(tester, 'user_password_submit');

      expect(inError('no te autoriza'), findsOneWidget);
      expect(console.auth.checkStatusTokens, hasLength(asked + 1));
      expect(byKey('console_nav_administration'), findsOneWidget);
    });

    testWidgets('M. 404: the account is gone, and the list is read again', (
      tester,
    ) async {
      await openPassword(tester, anaId);
      await fill(tester);
      final reads = console.users.listRequests.length;
      console.users.changeFailure = const NotFoundFailure(
        'La cuenta ya no existe en el servidor.',
      );
      await console.tap(tester, 'user_password_submit');

      expect(inError('La cuenta ya no existe'), findsOneWidget);
      expect(console.users.listRequests, hasLength(reads + 1));
    });

    testWidgets('N. 429 says how long to wait, and nothing is read again', (
      tester,
    ) async {
      await openPassword(tester, anaId);
      await fill(tester);
      final reads = console.users.listRequests.length;
      console.users.changeFailure = PasswordChangeRateLimitedFailure(
        const Duration(seconds: 42),
      );
      await console.tap(tester, 'user_password_submit');

      expect(inError('Espera 42 segundos'), findsOneWidget);
      expect(console.users.listRequests, hasLength(reads));
      expect(console.users.passwordChanges, hasLength(1));
    });

    testWidgets('O. 500 USER_REVOCATION_INCOMPLETE: saved, said, and not sent '
        'again', (tester) async {
      await failWith(
        tester,
        const UserRevocationIncompleteFailure(
          'La contraseña nueva quedó guardada, pero el servidor no terminó.',
        ),
      );
      await console.settle(tester);

      expect(inError('quedó guardada'), findsOneWidget);
      expect(inError('No se sabe'), findsNothing);
      expect(console.users.passwordChanges, hasLength(1));
      expect(find.byType(LoginPage), findsNothing);
    });

    testWidgets('O. the same with the own account: its token is refused '
        'already, so the session ends saying so', (tester) async {
      await failWith(
        tester,
        const UserRevocationIncompleteFailure(),
        id: technicianId,
      );

      expect(find.byType(LoginPage), findsOneWidget);
      expect(
        find.textContaining(kOwnPasswordRevocationIncompleteNotice),
        findsOneWidget,
      );
      expect(console.users.passwordChanges, hasLength(1));
      expectNoPassword(tester);
    });

    for (final failure in const [
      NetworkFailure(),
      TimeoutFailure(),
      ServerFailure(),
    ]) {
      testWidgets('P. ${failure.runtimeType}: the outcome is unknown, and it '
          'is not sent again', (tester) async {
        await failWith(tester, failure);
        await tester.pump(const Duration(seconds: 30));

        expect(inError('No se sabe si la contraseña cambió'), findsOneWidget);
        expect(inError('no se volvió a enviar'), findsOneWidget);
        expect(console.users.passwordChanges, hasLength(1));
        expect(find.byType(LoginPage), findsNothing);
      });
    }

    testWidgets('P. the own account, unknown: the session is left to the '
        'backend', (tester) async {
      await failWith(tester, const NetworkFailure(), id: technicianId);

      expect(inError('Si cambió, tu sesión se cerrará'), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(console.storage.stored, isNotNull);
    });
  });

  group('the session', () {
    testWidgets('R. signed out from another tab with the dialog open', (
      tester,
    ) async {
      await openPassword(tester, anaId);
      await fill(tester);

      console.storage.signOutFromAnotherTab();
      await console.settle(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expectNoPassword(tester);
      expect(console.users.changeCount, 0);
    });

    testWidgets('R. a 401 of another request with the dialog open', (
      tester,
    ) async {
      await openPassword(tester, anaId);
      await fill(tester);

      await console.rejectSession(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expectNoPassword(tester);
      expect(console.users.changeCount, 0);
    });

    for (final id in [anaId, technicianId]) {
      testWidgets('S. another identity while the change of '
          '${id == anaId ? 'another account' : 'the own one'} is on its way: '
          'its answer changes nothing', (tester) async {
        await openPassword(tester, id);
        await fill(tester);
        final gate = Completer<void>();
        console.users.changeGate = gate.future;
        await console.tap(tester, 'user_password_submit');

        console.storage.signInFromAnotherTab(somebodyElse);
        await console.settle(tester);
        gate.complete();
        await console.settle(tester);

        expect(find.byType(LoginPage), findsOneWidget);
        expect(
          find.textContaining(kReplacedInAnotherTabNotice),
          findsOneWidget,
        );
        expect(find.textContaining('Cambiaste tu contraseña'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(console.storage.token, somebodyElse.token);
        expectNoPassword(tester);
      });
    }

    testWidgets('T. the administrator assisting: changing another account '
        'leaves the assistance alone', (tester) async {
      console.holdAssistance();
      await console.pump(tester);
      await console.connectAssistance(tester);
      await console.tap(tester, 'console_nav_administration');
      await console.tap(tester, 'administration_area_users');
      await console.tap(tester, 'user_admin_password_$anaId');
      await fill(tester);
      await console.tap(tester, 'user_password_submit');
      await console.tap(tester, 'administration_back_to_assistance');

      expect(byKey('active_assistance_section'), findsOneWidget);
      expect(console.peers.sessions.single.isClosed, isFalse);
      expect(console.remoteSessions.closedIds, isEmpty);
    });

    testWidgets('T. the own account while assisting: the backend closes it '
        '(SYSTEM) and cuts the socket before answering; the console lets it '
        'go and signs out', (tester) async {
      console.holdAssistance();
      await console.pump(tester);
      await console.connectAssistance(tester);
      await console.tap(tester, 'console_nav_administration');
      await console.tap(tester, 'administration_area_users');
      await console.tap(tester, 'user_admin_password_$technicianId');
      await fill(tester);
      final gate = Completer<void>();
      console.users.changeGate = gate.future;
      // The verification the closed socket asks for takes its time.
      final verification = Completer<void>();
      console.auth
        ..checkStatusGate = verification.future
        ..checkStatusError = unauthorized;
      await console.tap(tester, 'user_password_submit');

      // What REALTIME.md says arrives before the 204.
      console.realtime
        ..emitRemoteSessionClosed(remoteSessionId, endedBy: 'SYSTEM')
        ..emitServerDisconnected();
      await console.settle(tester);
      gate.complete();
      await console.settle(tester);
      verification.complete();
      await console.settle(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.textContaining(kOwnPasswordChangedNotice), findsOneWidget);
      expect(console.peers.sessions.single.isClosed, isTrue);
      // Closed by the backend: the console never asks to close it itself.
      expect(console.remoteSessions.closedIds, isEmpty);
      expectNoPassword(tester);
    });

    testWidgets('T. if the closed socket got there first, the reason is made '
        'precise all the same', (tester) async {
      await openPassword(tester, technicianId);
      await fill(tester);
      final gate = Completer<void>();
      console.users.changeGate = gate.future;
      console.auth.checkStatusError = unauthorized;
      await console.tap(tester, 'user_password_submit');

      console.realtime.emitServerDisconnected();
      await console.settle(tester);
      expect(find.byType(LoginPage), findsOneWidget);
      gate.complete();
      await console.settle(tester);

      expect(find.textContaining(kOwnPasswordChangedNotice), findsOneWidget);
      expect(console.storage.stored, isNull);
      expectNoPassword(tester);
    });
  });

  testWidgets('U. the password reaches no log and no storage', (tester) async {
    final output = StringBuffer();
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => output.writeln(message);
    try {
      await openPassword(tester, anaId);
      await fill(tester);
      console.users.changeFailure = const NetworkFailure();
      await console.tap(tester, 'user_password_submit');
      console.users.changeFailure = null;
      await console.tap(tester, 'user_password_submit');
      await openOwnAndChange(tester, console, newPassword);
    } finally {
      debugPrint = original;
    }

    // Both changes went, and the second one ended the session.
    expect(console.users.passwordChanges, hasLength(3));
    expect(find.byType(LoginPage), findsOneWidget);
    expect(output.toString(), isNot(contains(newPassword)));
    expect(console.storage.stored, isNull);
    expectNoPassword(tester);
  });

  group('V. layout and accessibility', () {
    for (final width in const [1920.0, 1024.0, 768.0, 420.0, 360.0]) {
      testWidgets('nothing overflows at ${width.toInt()} px', (tester) async {
        await openPassword(tester, technicianId, size: Size(width, 760));
        expect(tester.takeException(), isNull);
        await console.tap(tester, 'user_password_submit');
        expect(find.text('Escribe una contraseña.'), findsOneWidget);
        await fill(tester);
        console.users.changeFailure = const NetworkFailure();
        await console.tap(tester, 'user_password_submit');
        expect(byKey('user_password_error'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await console.tap(tester, 'user_password_cancel');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('every control has a name', (tester) async {
      final semantics = tester.ensureSemantics();
      await openPassword(tester, anaId);

      expect(find.bySemanticsLabel('Nueva contraseña'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Confirmar nueva contraseña'),
        findsOneWidget,
      );
      expect(find.byTooltip('Mostrar nueva contraseña'), findsOneWidget);
      expect(
        find.byTooltip('Mostrar confirmar nueva contraseña'),
        findsOneWidget,
      );
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  });
}

/// Opens the dialog of the administrator's own account and changes it.
Future<void> openOwnAndChange(
  WidgetTester tester,
  AdministrationConsole console,
  String password,
) async {
  await console.tap(tester, 'user_admin_password_$technicianId');
  await tester.enterText(byKey('user_password_new'), password);
  await tester.enterText(byKey('user_password_confirmation'), password);
  await tester.pump();
  await console.tap(tester, 'user_password_submit');
}

final somebodyElse = buildSession(
  user: buildUser(
    id: '22222222-2222-4222-8222-222222222222',
    email: 'otro@example.com',
    fullName: 'Otra Persona',
    roles: const [UserRole.tecnico],
  ),
  token: 'another-tab-jwt',
);
