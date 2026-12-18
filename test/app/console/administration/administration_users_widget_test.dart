import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/user_administration/domain/entities/user_list_request.dart';

import '../../../support/administration_console_harness.dart';
import '../../../support/console_test_doubles.dart';
import '../../../support/user_administration_test_doubles.dart';
import '../../../support/user_form_driver.dart';

/// WEB Prompt 40: the administration of accounts, as an administrator uses it.
/// What happens to it when the session changes is in
/// `administration_users_session_widget_test.dart`.
void main() {
  late AdministrationConsole console;

  setUp(() => console = AdministrationConsole());
  tearDown(() => console.dispose());

  group('the list', () {
    testWidgets('is read when it is opened, and not before', (tester) async {
      await console.open(tester);
      expect(console.users.listRequests, isEmpty);

      await console.tap(tester, 'administration_area_users');

      expect(console.users.listRequests, hasLength(1));
      expect(inUserRow(anaId, 'Ana Torres'), findsOneWidget);
      expect(inUserRow(anaId, 'ana@example.com'), findsOneWidget);
      expect(inUserRow(anaId, 'Técnico'), findsOneWidget);
      expect(inUserRow(anaId, 'ACTIVA'), findsOneWidget);
      expect(inUserRow(anaId, 'DESACTIVAR'), findsOneWidget);
      expect(inUserRow(juanId, 'INACTIVA'), findsOneWidget);
      expect(inUserRow(juanId, 'ACTIVAR'), findsOneWidget);
      expect(
        tester.widget<Text>(byKey('user_admin_pagination_summary')).data,
        '1–3 de 3 usuarios · Página 1 de 1',
      );
    });

    testWidgets("the administrator's own account has no action", (
      tester,
    ) async {
      await console.openUsers(tester);

      expect(inUserRow(technicianId, 'Tu cuenta'), findsOneWidget);
      expect(
        find.descendant(
          of: userRow(technicianId),
          matching: find.byType(OutlinedButton),
        ),
        findsNothing,
      );
    });

    testWidgets('search, filters and pages are asked to the backend', (
      tester,
    ) async {
      console.users.users = [
        for (var i = 0; i < 30; i++)
          buildAdministeredUser(
            id: 'id-$i',
            fullName: 'Persona ${'$i'.padLeft(2, '0')}',
            email: 'p$i@example.com',
          ),
        ...console.users.users,
      ];
      await console.openUsers(tester);
      await console.tap(tester, 'user_admin_next_page');
      expect(console.users.listRequests.last.page, 2);

      await tester.enterText(byKey('user_admin_search'), 'torres');
      await tester.pump(const Duration(milliseconds: 400));
      await console.settle(tester);
      expect(
        console.users.listRequests.last,
        UserListRequest(
          filters: UserFilters(search: 'torres'),
          page: 1,
          limit: 20,
        ),
      );
      expect(userRow(anaId), findsOneWidget);
      expect(userRow(juanId), findsNothing);

      await console.tap(tester, 'user_admin_state_inactive');
      expect(byKey('user_admin_no_results'), findsOneWidget);
      await console.tap(tester, 'user_admin_clear_query');
      expect(
        tester.widget<TextField>(byKey('user_admin_search')).controller!.text,
        isEmpty,
      );
      await console.tap(tester, 'user_admin_role_admin');
      expect(
        console.users.listRequests.last.filters,
        UserFilters(role: UserRole.admin),
      );
      expect(userRow(technicianId), findsOneWidget);
      expect(userRow(anaId), findsNothing);
    });

    testWidgets('ACTUALIZAR reads what is on screen, and only that', (
      tester,
    ) async {
      await console.openUsers(tester);
      final devices = console.devices.loadCount;

      await console.tap(tester, 'console_refresh_button');
      expect(console.users.listRequests, hasLength(2));
      expect(console.devices.loadCount, devices);

      await console.tap(tester, 'administration_area_devices');
      await console.tap(tester, 'console_refresh_button');
      expect(console.users.listRequests, hasLength(2));
      expect(console.devices.loadCount, devices + 1);
    });

    testWidgets('each tab keeps what was searched in it', (tester) async {
      await console.open(tester);
      await tester.enterText(byKey('device_admin_search'), 'tolva');
      await console.settle(tester);
      await console.tap(tester, 'administration_area_users');
      await console.tap(tester, 'user_admin_role_tecnico');
      await console.tap(tester, 'administration_area_devices');
      expect(adminRow(deviceB), findsNothing);
      expect(adminRow(deviceId), findsOneWidget);

      await console.tap(tester, 'administration_area_users');
      expect(userRow(technicianId), findsNothing);
      expect(userRow(anaId), findsOneWidget);
    });

    testWidgets('an error offers to retry', (tester) async {
      console.users.listFailure = const TimeoutFailure();
      await console.openUsers(tester);
      expect(byKey('user_admin_error'), findsOneWidget);

      console.users.listFailure = null;
      await tester.tap(find.text('REINTENTAR'));
      await console.settle(tester);
      expect(userRow(anaId), findsOneWidget);
    });
  });

  group('creating an account', () {
    testWidgets('a technician, by default', (tester) async {
      await openUserForm(tester, console);
      await fillUserForm(
        tester,
        fullName: ' Nueva Persona ',
        email: 'Nueva@Example.com',
      );
      await console.tap(tester, 'user_form_submit');

      final sent = console.users.created.single;
      expect(sent.roles, {UserRole.tecnico});
      expect(sent.fullName, 'Nueva Persona');
      expect(sent.email, 'nueva@example.com');
      expect(sent.password, secretPassword);
      expect(byKey('user_create_dialog'), findsNothing);
      expect(
        find.text('Cuenta creada: Nueva Persona (nueva@example.com).'),
        findsOneWidget,
      );
      // The list was read again, and shows it.
      expect(userRow(createdUserId), findsOneWidget);
    });

    testWidgets('another administrator is asked about first', (tester) async {
      await openUserForm(tester, console);
      await fillUserForm(tester);
      await console.tap(tester, 'user_form_role_admin');
      await console.tap(tester, 'user_form_role_tecnico');
      await console.tap(tester, 'user_form_submit');

      expect(byKey('user_form_confirm_admin'), findsOneWidget);
      expect(console.users.created, isEmpty);

      // Going back finds the form as it was.
      await console.tap(tester, 'user_form_confirm_back');
      expect(find.text('Nueva Persona'), findsOneWidget);
      await console.tap(tester, 'user_form_submit');
      await console.tap(tester, 'user_form_confirm_create');

      expect(console.users.created.single.roles, {UserRole.admin});
      expect(userRow(createdUserId), findsOneWidget);
    });

    testWidgets('nothing invalid is sent, and each mistake is named', (
      tester,
    ) async {
      await openUserForm(tester, console);
      await console.tap(tester, 'user_form_submit');
      for (final message in [
        'Escribe el nombre completo.',
        'Escribe el correo electrónico.',
        'Escribe una contraseña.',
        'Repite la contraseña.',
      ]) {
        expect(find.text(message), findsOneWidget);
      }

      await fillUserForm(
        tester,
        email: 'nueva@example',
        password: 'abc12345',
        confirmation: 'abc1234',
      );
      await console.tap(tester, 'user_form_role_tecnico');
      await console.tap(tester, 'user_form_submit');
      for (final message in [
        'El correo electrónico no es válido.',
        'Falta una mayúscula.',
        'Las contraseñas no coinciden.',
        'Elige al menos un rol.',
      ]) {
        expect(find.text(message), findsOneWidget);
      }
      expect(console.users.created, isEmpty);
    });

    testWidgets('the passwords can be shown and hidden', (tester) async {
      await openUserForm(tester, console);
      bool isHidden(String key) => tester
          .widget<EditableText>(
            find.descendant(
              of: byKey(key),
              matching: find.byType(EditableText),
            ),
          )
          .obscureText;
      expect(isHidden('user_form_password'), isTrue);
      expect(isHidden('user_form_confirmation'), isTrue);
      expect(isHidden('user_form_email'), isFalse);

      await console.tap(tester, 'user_form_toggle_password');
      expect(isHidden('user_form_password'), isFalse);
      expect(isHidden('user_form_confirmation'), isFalse);
    });

    testWidgets('pressed twice, sent once; and it cannot be closed meanwhile', (
      tester,
    ) async {
      final gate = Completer<void>();
      console.users.changeGate = gate.future;
      await openUserForm(tester, console);
      await fillUserForm(tester);
      await tester.ensureVisible(byKey('user_form_submit'));
      await tester.pump();
      await tester.tap(byKey('user_form_submit'));
      await tester.tap(byKey('user_form_submit'));
      await console.settle(tester);

      expect(console.users.created, hasLength(1));
      expect(isButtonEnabled(tester, 'user_form_submit'), isFalse);
      expect(isButtonEnabled(tester, 'user_form_cancel'), isFalse);

      gate.complete();
      await console.settle(tester);
      expect(byKey('user_create_dialog'), findsNothing);
    });

    testWidgets('a repeated email says so, and can be looked up', (
      tester,
    ) async {
      await openUserForm(tester, console);
      await fillUserForm(tester, email: 'JUAN@example.com');
      await console.tap(tester, 'user_form_submit');

      expect(byKey('user_create_dialog'), findsOneWidget);
      expect(
        find.textContaining('Ya existe una cuenta con ese correo'),
        findsOneWidget,
      );

      await console.tap(tester, 'user_form_look_up');
      expect(byKey('user_create_dialog'), findsNothing);
      expect(
        console.users.listRequests.last.filters,
        UserFilters(search: 'juan@example.com'),
      );
      expect(userRow(juanId), findsOneWidget);
    });

    testWidgets('a lost answer is not sent again: the list says whether it was '
        'created', (tester) async {
      console.users
        ..changeFailure = const TimeoutFailure()
        ..isAnswerLost = true;
      await openUserForm(tester, console);
      await fillUserForm(tester);
      await console.tap(tester, 'user_form_submit');
      await tester.pump(const Duration(seconds: 30));

      expect(console.users.created, hasLength(1));
      expect(
        find.textContaining('La cuenta pudo haberse creado'),
        findsOneWidget,
      );

      await console.tap(tester, 'user_form_look_up');
      expect(userRow(createdUserId), findsOneWidget);
      expect(console.users.created, hasLength(1));
    });

    testWidgets('closing it forgets the passwords', (tester) async {
      await openUserForm(tester, console);
      await fillUserForm(tester);
      // Seen when it is wiped: afterwards the controller is gone with the form.
      final seen = <String>[];
      final password = tester
          .widget<TextFormField>(
            find.descendant(
              of: byKey('user_form_password'),
              matching: find.byType(TextFormField),
            ),
          )
          .controller!;
      expect(password.text, secretPassword);
      password.addListener(() => seen.add(password.text));

      await console.tap(tester, 'user_form_cancel');
      expect(seen.last, isEmpty);

      await console.tap(tester, 'user_admin_create');
      expect(find.text('Nueva Persona'), findsNothing);
      expect(find.text(secretPassword), findsNothing);
    });

    testWidgets('no password is printed nor stored', (tester) async {
      final printed = <String>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add(message ?? '');
      try {
        console.users.changeFailure = const ServerFailure();
        await openUserForm(tester, console);
        await fillUserForm(tester);
        await console.tap(tester, 'user_form_submit');
        console.users.changeFailure = null;
        await console.tap(tester, 'user_form_submit');
      } finally {
        debugPrint = original;
      }
      expect(console.users.created, hasLength(2));
      expect(printed.join('\n'), isNot(contains(secretPassword)));
      expect(console.storage.token, isNot(contains(secretPassword)));
    });
  });

  group('activating and deactivating', () {
    testWidgets('asks first, saying what it does; cancelling does nothing', (
      tester,
    ) async {
      await console.openUsers(tester);
      await console.tap(tester, 'user_admin_access_$anaId');

      expect(byKey('user_deactivate_dialog'), findsOneWidget);
      for (final text in [
        'Pierde el acceso en el momento',
        'revoca todas sus conexiones',
        'el sistema la finaliza',
      ]) {
        expect(find.textContaining(text), findsOneWidget);
      }
      await console.tap(tester, 'user_access_cancel');
      expect(console.users.accessChanges, isEmpty);
    });

    testWidgets('and back, each time read again from the backend', (
      tester,
    ) async {
      await console.openUsers(tester);
      await console.tap(tester, 'user_admin_access_$anaId');
      await console.tap(tester, 'user_access_confirm');
      expect(console.users.accessChanges.single, (id: anaId, isActive: false));
      expect(inUserRow(anaId, 'INACTIVA'), findsOneWidget);
      expect(
        find.text('La cuenta de Ana Torres quedó desactivada.'),
        findsOneWidget,
      );

      await console.tap(tester, 'user_admin_access_$anaId');
      expect(find.textContaining('iniciar sesión de nuevo'), findsOneWidget);
      expect(find.textContaining('no se recupera ninguna'), findsOneWidget);
      await console.tap(tester, 'user_access_confirm');
      expect(inUserRow(anaId, 'ACTIVA'), findsOneWidget);
    });

    testWidgets(
      'an account that no longer matches the filter leaves the page',
      (tester) async {
        await console.openUsers(tester);
        await console.tap(tester, 'user_admin_state_active');
        await console.tap(tester, 'user_admin_access_$anaId');
        await console.tap(tester, 'user_access_confirm');

        expect(userRow(anaId), findsNothing);
        expect(
          find.text('La cuenta de Ana Torres quedó desactivada.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('another administrator is warned about', (tester) async {
      console.users.users = [
        ...console.users.users,
        buildAdministeredUser(
          id: 'other-admin',
          fullName: 'Otra Admin',
          email: 'otra@example.com',
          roles: const [UserRole.admin],
        ),
      ];
      await console.openUsers(tester);
      await console.tap(tester, 'user_admin_access_other-admin');
      expect(byKey('user_access_administrator_warning'), findsOneWidget);
    });

    for (final (failure, text) in const [
      (NotFoundFailure('La cuenta ya no existe.'), 'La cuenta ya no existe.'),
      (ConflictFailure('No puedes.'), 'No puedes.'),
      (TooManyRequestsFailure(), 'demasiadas solicitudes'),
      (NetworkFailure(), 'repetirlo es seguro'),
    ]) {
      testWidgets('${failure.runtimeType} stays in the dialog', (tester) async {
        await console.openUsers(tester);
        console.users.changeFailure = failure;
        await console.tap(tester, 'user_admin_access_$anaId');
        await console.tap(tester, 'user_access_confirm');

        expect(
          find.descendant(
            of: byKey('user_access_error'),
            matching: find.textContaining(text),
          ),
          findsOneWidget,
        );
        expect(inUserRow(anaId, 'ACTIVA'), findsOneWidget);
      });
    }
  });

  testWidgets('a technician finds none of it, nor asks for it', (tester) async {
    console.auth.checkStatusResponse = sessionWith(const [UserRole.tecnico]);
    await console.pump(tester);

    expect(byKey('console_nav_administration'), findsNothing);
    expect(find.text('Usuarios', skipOffstage: false), findsNothing);
    expect(console.users.listRequests, isEmpty);
  });

  testWidgets('an assistance in progress survives all of it', (tester) async {
    console.holdAssistance();
    await console.pump(tester);
    await console.connectAssistance(tester);
    final currentReads = console.remoteSessions.currentCount;

    await console.tap(tester, 'console_nav_administration');
    await console.tap(tester, 'administration_area_users');
    expect(byKey('administration_live_assistance_notice'), findsOneWidget);
    await console.tap(tester, 'user_admin_create');
    await fillUserForm(tester);
    await console.tap(tester, 'user_form_submit');
    await console.tap(tester, 'user_admin_access_$anaId');
    await console.tap(tester, 'user_access_confirm');
    await console.tap(tester, 'administration_back_to_assistance');

    expect(byKey('active_assistance_section'), findsOneWidget);
    expect(console.peers.sessions.single.isClosed, isFalse);
    expect(console.renderers.last.isDisplaying, isTrue);
    expect(console.remoteSessions.currentCount, currentReads);
    expect(console.remoteSessions.closedIds, isEmpty);
    await console.tap(tester, 'remote_home_button');
    expect(console.peers.last.sentRemoteControlCommands, hasLength(1));
  });

  for (final width in const [
    1920.0,
    1280.0,
    1024.0,
    768.0,
    600.0,
    420.0,
    360.0,
  ]) {
    testWidgets('nothing overflows at ${width.toInt()} px', (tester) async {
      console.users.users = [
        ...console.users.users,
        buildAdministeredUser(
          id: 'long',
          fullName: 'María de los Ángeles Fernández de la Vega y Bustamante',
          email:
              'maria.fernandez.de.la.vega.y.bustamante@empresa-larga.example.com',
          roles: const [UserRole.tecnico, UserRole.admin, UserRole.sales],
        ),
      ];
      await console.openUsers(tester, size: Size(width, 860));
      expect(tester.takeException(), isNull);
      expect(
        byKey(width >= 1024 ? 'user_admin_table' : 'user_admin_cards'),
        findsOneWidget,
      );

      await console.tap(tester, 'user_admin_create');
      await console.tap(tester, 'user_form_role_admin');
      await console.tap(tester, 'user_form_submit');
      expect(tester.takeException(), isNull);
      await fillUserForm(tester);
      await console.tap(tester, 'user_form_submit');
      expect(byKey('user_form_confirm_admin'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await console.tap(tester, 'user_form_confirm_back');
      await console.tap(tester, 'user_form_cancel');

      await console.tap(tester, 'user_admin_access_long');
      expect(tester.takeException(), isNull);
      await console.tap(tester, 'user_access_cancel');
    });
  }
}
