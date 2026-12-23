import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/presentation/bloc/user_session/user_session_bloc.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/user_administration/domain/failures/user_administration_failures.dart';

import '../../../support/administration_console_harness.dart';
import '../../../support/auth_test_doubles.dart';
import '../../../support/console_test_doubles.dart';
import '../../../support/user_administration_test_doubles.dart';
import '../../../support/user_form_driver.dart';

/// ELIMINAR USUARIO: who has it, never on the own account, what the
/// confirmation says, every answer of `DELETE /auth/users/:id`, the session
/// changing under it, and the list after it.
void main() {
  late AdministrationConsole console;

  setUp(() => console = AdministrationConsole());
  tearDown(() => console.dispose());

  Future<void> openDelete(
    WidgetTester tester, {
    String id = anaId,
    Size size = const Size(1600, 1300),
  }) async {
    await console.openUsers(tester, size: size);
    await console.tap(tester, 'user_admin_delete_$id');
    expect(byKey('user_delete_dialog'), findsOneWidget);
  }

  Finder inDialog(String text) => find.descendant(
    of: byKey('user_delete_dialog'),
    matching: find.textContaining(text),
  );

  group('who has it', () {
    testWidgets('every account but the own one, active or not, next to the '
        'actions that stay', (tester) async {
      await console.openUsers(tester);

      for (final id in [anaId, juanId]) {
        expect(byKey('user_admin_delete_$id'), findsOneWidget);
        expect(inUserRow(id, 'ELIMINAR USUARIO'), findsOneWidget);
        expect(byKey('user_admin_password_$id'), findsOneWidget);
        expect(byKey('user_admin_access_$id'), findsOneWidget);
      }
      expect(byKey('user_admin_delete_$technicianId'), findsNothing);
      expect(inUserRow(technicianId, 'Tu cuenta'), findsOneWidget);
      expect(inUserRow(technicianId, 'ELIMINAR USUARIO'), findsNothing);
    });

    testWidgets('a technician: nowhere', (tester) async {
      console.auth.checkStatusResponse = sessionWith(const [UserRole.tecnico]);
      await console.pump(tester);

      expect(byKey('console_nav_administration'), findsNothing);
      expect(find.text('ELIMINAR USUARIO', skipOffstage: false), findsNothing);
      expect(console.users.deletions, isEmpty);
    });
  });

  group('the confirmation', () {
    testWidgets('names the account and says it loses the access for good', (
      tester,
    ) async {
      await openDelete(tester);

      expect(find.text('¿Eliminar la cuenta?'), findsOneWidget);
      expect(tester.widget<Text>(byKey('user_delete_name')).data, 'Ana Torres');
      expect(
        tester.widget<Text>(byKey('user_delete_email')).data,
        'ana@example.com',
      );
      expect(inDialog('Pierde el acceso para siempre'), findsOneWidget);
      for (final fact in [
        'El servidor corta sus conexiones',
        'el sistema la finaliza',
        'No se puede deshacer',
        'Su historial se conserva',
        'Su correo queda libre',
        'Usa DESACTIVAR',
      ]) {
        expect(inDialog(fact), findsOneWidget, reason: fact);
      }
      expect(byKey('user_delete_administrator_note'), findsNothing);
      expect(console.users.deletions, isEmpty);
    });

    testWidgets('an inactive account says so', (tester) async {
      await openDelete(tester, id: juanId);

      expect(inDialog('Cuenta inactiva'), findsOneWidget);
      expect(inDialog('Ya está desactivada'), findsOneWidget);
    });

    testWidgets('another administrator: it also loses the administration, '
        'and an active one always remains', (tester) async {
      console.users.users = [
        ...console.users.users,
        buildAdministeredUser(
          id: createdUserId,
          email: 'otra.admin@example.com',
          fullName: 'Otra Admin',
          roles: const [UserRole.admin],
        ),
      ];
      await openDelete(tester, id: createdUserId);

      expect(byKey('user_delete_administrator_note'), findsOneWidget);
      expect(inDialog('al menos un administrador activo'), findsOneWidget);
    });

    testWidgets('CANCELAR: nothing sent, nothing read', (tester) async {
      await openDelete(tester);
      final reads = console.users.listRequests.length;

      await console.tap(tester, 'user_delete_cancel');

      expect(byKey('user_delete_dialog'), findsNothing);
      expect(console.users.deletions, isEmpty);
      expect(console.users.listRequests, hasLength(reads));
      expect(userRow(anaId), findsOneWidget);
    });
  });

  group('deleted', () {
    testWidgets('one request; the dialog closes, says so, and the list is read '
        'again without it', (tester) async {
      await openDelete(tester);
      final reads = console.users.listRequests.length;

      await console.tap(tester, 'user_delete_confirm');

      expect(console.users.deletions, [anaId]);
      expect(byKey('user_delete_dialog'), findsNothing);
      expect(
        find.text('Se eliminó la cuenta de Ana Torres (ana@example.com).'),
        findsOneWidget,
      );
      expect(console.users.listRequests, hasLength(reads + 1));
      expect(userRow(anaId), findsNothing);
      expect(userRow(juanId), findsOneWidget);
      // The administrator goes on, with their own session.
      expect(find.byType(LoginPage), findsNothing);
      expect(console.storage.stored!.userId, technicianId);
    });

    testWidgets('a double click: one request, and no closing meanwhile', (
      tester,
    ) async {
      final gate = Completer<void>();
      console.users.changeGate = gate.future;
      await openDelete(tester);

      await tester.tap(byKey('user_delete_confirm'));
      await tester.pump();
      await tester.tap(byKey('user_delete_confirm'), warnIfMissed: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await console.settle(tester);

      expect(console.users.deletions, hasLength(1));
      expect(isButtonEnabled(tester, 'user_delete_cancel'), isFalse);
      expect(byKey('user_delete_dialog'), findsOneWidget);

      gate.complete();
      await console.settle(tester);
      expect(byKey('user_delete_dialog'), findsNothing);
      expect(console.users.deletions, hasLength(1));
    });

    testWidgets('the search on screen stays, and is read again', (
      tester,
    ) async {
      await console.openUsers(tester);
      await tester.enterText(byKey('user_admin_search'), 'ana');
      await console.settle(tester);
      await tester.pump(const Duration(milliseconds: 400));
      await console.settle(tester);
      expect(userRow(anaId), findsOneWidget);

      await console.tap(tester, 'user_admin_delete_$anaId');
      await console.tap(tester, 'user_delete_confirm');

      expect(console.users.listRequests.last.filters.search, 'ana');
      expect(userRow(anaId), findsNothing);
    });

    testWidgets('the only account of the last page: the page before is '
        'shown', (tester) async {
      console.users.users = [
        for (var i = 0; i < 20; i++)
          buildAdministeredUser(
            id: 'c0000000-0000-4000-8000-${'$i'.padLeft(12, '0')}',
            email: 'cuenta$i@example.com',
            fullName: 'Cuenta ${'$i'.padLeft(2, '0')}',
          ),
        buildAdministeredUser(
          id: juanId,
          email: 'zz@example.com',
          fullName: 'Zulema Zárate',
        ),
      ];
      await console.openUsers(tester);
      await console.tap(tester, 'user_admin_next_page');
      expect(userRow(juanId), findsOneWidget);

      await console.tap(tester, 'user_admin_delete_$juanId');
      await console.tap(tester, 'user_delete_confirm');

      expect(console.users.listRequests.last.page, 1);
      expect(userRow(juanId), findsNothing);
      expect(find.textContaining('Página 1 de 1'), findsOneWidget);
    });
  });

  group('errors', () {
    Future<void> failWith(WidgetTester tester, Failure failure) async {
      await openDelete(tester);
      console.users.changeFailure = failure;
      await console.tap(tester, 'user_delete_confirm');
    }

    testWidgets('404: another administrator deleted it — nothing to repeat, '
        'the list read again', (tester) async {
      await openDelete(tester);
      console.users.users = [
        for (final user in console.users.users)
          if (user.id != anaId) user,
      ];

      await console.tap(tester, 'user_delete_confirm');

      expect(inDialog('otro administrador'), findsOneWidget);
      expect(inDialog('El listado se actualizó.'), findsOneWidget);
      expect(byKey('user_delete_confirm'), findsNothing);
      await console.tap(tester, 'user_delete_cancel');
      expect(userRow(anaId), findsNothing);
    });

    testWidgets('409 LAST_ACTIVE_ADMIN: said, nothing changed', (tester) async {
      await failWith(
        tester,
        const UserDeletionProtectedFailure.lastActiveAdministrator(),
      );

      expect(inDialog('al menos un administrador activo'), findsWidgets);
      expect(inDialog('No cambió nada'), findsOneWidget);
      expect(byKey('user_delete_error'), findsOneWidget);
      expect(userRow(anaId), findsOneWidget);
    });

    testWidgets('409 LAST_USER: said, nothing changed', (tester) async {
      await failWith(tester, const UserDeletionProtectedFailure.lastAccount());

      expect(inDialog('al menos una cuenta'), findsOneWidget);
    });

    testWidgets('401 — this administrator was deleted or deactivated '
        'meanwhile: the login page, and nothing of the dialog', (tester) async {
      await failWith(tester, const AuthFailure());

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('ana@example.com', skipOffstage: false), findsNothing);
    });

    testWidgets('403 because the role is gone: no administration left', (
      tester,
    ) async {
      await openDelete(tester);
      console.auth.checkStatusResponse = sessionWith(const [UserRole.tecnico]);
      console.users.changeFailure = const ForbiddenFailure();
      await console.tap(tester, 'user_delete_confirm');
      await console.settle(tester);

      expect(find.byType(LoginPage), findsNothing);
      expect(byKey('console_nav_administration'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('429: said, nothing applied, nothing read again', (
      tester,
    ) async {
      await openDelete(tester);
      final reads = console.users.listRequests.length;
      console.users.changeFailure = const TooManyRequestsFailure();

      await console.tap(tester, 'user_delete_confirm');

      expect(inDialog('demasiadas solicitudes'), findsOneWidget);
      expect(console.users.listRequests, hasLength(reads));
      expect(isButtonEnabled(tester, 'user_delete_confirm'), isTrue);
    });

    testWidgets('500 USER_REVOCATION_INCOMPLETE: it IS deleted; REPETIR '
        'completes it', (tester) async {
      await openDelete(tester);
      console.users
        ..changeFailure = const UserRevocationIncompleteFailure(
          'La cuenta quedó eliminada, pero el servidor no terminó de cerrar '
          'sus sesiones y conexiones. Repite la eliminación para completarla.',
        )
        ..isAnswerLost = true;

      await console.tap(tester, 'user_delete_confirm');

      expect(inDialog('quedó eliminada'), findsOneWidget);
      expect(find.text('REPETIR ELIMINACIÓN'), findsOneWidget);
      expect(userRow(anaId), findsNothing);

      console.users
        ..changeFailure = null
        ..isAnswerLost = false;
      await console.tap(tester, 'user_delete_confirm');

      expect(byKey('user_delete_dialog'), findsNothing);
      expect(
        find.text('Se eliminó la cuenta de Ana Torres (ana@example.com).'),
        findsOneWidget,
      );
      expect(console.users.deletions, hasLength(2));
    });
  });

  group('the answer is lost', () {
    testWidgets('it was applied: looked for by its email, not listed, and '
        'nothing is sent again', (tester) async {
      await openDelete(tester);
      console.users
        ..changeFailure = const NetworkFailure()
        ..isAnswerLost = true;

      await console.tap(tester, 'user_delete_confirm');

      expect(
        console.users.listRequests.any(
          (request) => request.filters.search == 'ana@example.com',
        ),
        isTrue,
      );
      expect(byKey('user_delete_dialog'), findsNothing);
      expect(
        find.textContaining(
          'No llegó la respuesta del servidor, pero la cuenta de Ana Torres '
          '(ana@example.com) ya no figura en el listado: quedó eliminada.',
        ),
        findsOneWidget,
      );
      expect(console.users.deletions, hasLength(1));
    });

    testWidgets('it was not: still listed, and only then may it be tried '
        'again', (tester) async {
      await openDelete(tester);
      console.users.changeFailure = const TimeoutFailure();

      await console.tap(tester, 'user_delete_confirm');

      expect(byKey('user_delete_still_listed'), findsOneWidget);
      expect(console.users.deletions, hasLength(1));

      console.users.changeFailure = null;
      await console.tap(tester, 'user_delete_confirm');
      expect(byKey('user_delete_dialog'), findsNothing);
      expect(console.users.deletions, hasLength(2));
    });

    testWidgets('the list cannot be read either: only COMPROBAR DE NUEVO', (
      tester,
    ) async {
      await openDelete(tester);
      console.users
        ..changeFailure = const ServerFailure()
        ..listFailure = const NetworkFailure();

      await console.tap(tester, 'user_delete_confirm');

      expect(byKey('user_delete_check_failed'), findsOneWidget);
      expect(byKey('user_delete_confirm'), findsNothing);

      console.users.listFailure = null;
      await console.tap(tester, 'user_delete_check');
      expect(byKey('user_delete_still_listed'), findsOneWidget);
      expect(console.users.deletions, hasLength(1));
    });
  });

  group('the session changes', () {
    testWidgets('another account signs in in another tab with the dialog '
        'open: nothing of it is left', (tester) async {
      await openDelete(tester);

      console.storage.signInFromAnotherTab(_somebodyElse);
      await tester.pump();
      await tester.pump();

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.textContaining(kReplacedInAnotherTabNotice), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(console.users.deletions, isEmpty);
    });

    testWidgets('an answer that arrives afterwards touches nothing', (
      tester,
    ) async {
      final gate = Completer<void>();
      console.users.changeGate = gate.future;
      await openDelete(tester);
      await tester.tap(byKey('user_delete_confirm'));
      await tester.pump();
      final reads = console.users.listRequests.length;

      console.storage.signOutFromAnotherTab();
      await console.settle(tester);
      gate.complete();
      await console.settle(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(console.users.listRequests, hasLength(reads));
    });
  });

  group('layout and accessibility', () {
    for (final width in const [1920.0, 1024.0, 768.0, 420.0, 360.0]) {
      testWidgets('nothing overflows at ${width.toInt()} px', (tester) async {
        await openDelete(tester, size: Size(width, 760));
        expect(tester.takeException(), isNull);

        console.users.changeFailure =
            const UserDeletionProtectedFailure.lastActiveAdministrator();
        await console.tap(tester, 'user_delete_confirm');
        expect(byKey('user_delete_error'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await console.tap(tester, 'user_delete_cancel');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('every control has a name, the contrast is enough, and what '
        'happens is announced', (tester) async {
      final semantics = tester.ensureSemantics();
      await console.openUsers(tester);
      expect(find.bySemanticsLabel('ELIMINAR USUARIO'), findsNWidgets(2));
      await console.tap(tester, 'user_admin_delete_$anaId');

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      console.users.changeFailure = const TooManyRequestsFailure();
      await console.tap(tester, 'user_delete_confirm');
      expect(
        find.ancestor(
          of: byKey('user_delete_error'),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.liveRegion == true,
          ),
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });
}

final _somebodyElse = buildSession(
  user: buildUser(
    id: '22222222-2222-4222-8222-222222222222',
    email: 'otro@example.com',
    fullName: 'Otra Persona',
    roles: const [UserRole.tecnico],
  ),
  token: 'another-tab-jwt',
);
