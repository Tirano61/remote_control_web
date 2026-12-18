import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/domain/usecases/log_in.dart'
    show kTechnicianConsoleAccessDeniedMessage;
import 'package:remote_control_web/features/auth/presentation/bloc/user_session/user_session_bloc.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';

import '../../../support/administration_console_harness.dart';
import '../../../support/auth_test_doubles.dart';
import '../../../support/console_test_doubles.dart';
import '../../../support/user_administration_test_doubles.dart';
import '../../../support/user_form_driver.dart';

/// WEB Prompt 40: the administration of accounts when the session of the
/// administrator ends, changes hands or loses the role.
void main() {
  late AdministrationConsole console;

  setUp(() => console = AdministrationConsole());
  tearDown(() => console.dispose());

  /// Nothing that belongs to the accounts is left, anywhere in the tree.
  void expectNoAccounts(WidgetTester tester) {
    for (final text in [
      'ana@example.com',
      'juan@example.com',
      'USUARIOS',
      secretPassword,
    ]) {
      expect(find.text(text, skipOffstage: false), findsNothing);
    }
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  }

  testWidgets('creating an account leaves the administrator signed in, with '
      'their own token', (tester) async {
    await openUserForm(tester, console);
    final before = console.storage.stored;
    await fillUserForm(tester);
    await console.tap(tester, 'user_form_submit');

    expect(userRow(createdUserId), findsOneWidget);
    expect(console.storage.stored, before);
    expect(console.storage.stored!.userId, technicianId);
    expect(console.auth.loginCalls, isEmpty);
    expect(find.byType(LoginPage), findsNothing);
  });

  testWidgets('a 401 of a change ends it', (tester) async {
    await openUserForm(tester, console);
    await fillUserForm(tester);
    console.users.changeFailure = const AuthFailure();
    await console.tap(tester, 'user_form_submit');

    expect(find.byType(LoginPage), findsOneWidget);
    expectNoAccounts(tester);
  });

  testWidgets('a 401 of the list ends it', (tester) async {
    console.users.listFailure = const AuthFailure();
    await console.openUsers(tester);
    expect(find.byType(LoginPage), findsOneWidget);
    expectNoAccounts(tester);
  });

  testWidgets('another tab signs in as somebody else: at once, without asking, '
      'and the new session is left alone', (tester) async {
    await console.openUsers(tester);
    await console.tap(tester, 'user_admin_access_$anaId');
    final asked = console.auth.checkStatusTokens.length;

    console.storage.signInFromAnotherTab(technicianSessionElsewhere);
    await tester.pump();
    await tester.pump();

    expect(find.byType(LoginPage), findsOneWidget);
    expectNoAccounts(tester);
    expect(find.textContaining(kReplacedInAnotherTabNotice), findsOneWidget);
    expect(console.storage.token, technicianSessionElsewhere.token);
    expect(console.auth.checkStatusTokens, hasLength(asked));
  });

  testWidgets('answers that arrive afterwards bring nothing back', (
    tester,
  ) async {
    final gate = Completer<void>();
    await openUserForm(tester, console);
    await fillUserForm(tester);
    console.users
      ..changeGate = gate.future
      ..holdLists = true;
    await console.tap(tester, 'user_form_submit');
    final reads = console.users.listRequests.length;

    console.storage.signInFromAnotherTab(technicianSessionElsewhere);
    await console.settle(tester);
    gate.complete();
    await console.settle(tester);

    expect(find.byType(LoginPage), findsOneWidget);
    expectNoAccounts(tester);
    expect(console.users.listRequests, hasLength(reads));
    expect(console.storage.token, technicianSessionElsewhere.token);
  });

  testWidgets('a token renewed by another tab interrupts nothing', (
    tester,
  ) async {
    await openUserForm(tester, console);
    await fillUserForm(tester);

    console.storage.signInFromAnotherTab(
      buildSession(
        user: sessionWith(const [UserRole.admin]).user,
        token: 'renewed-by-another-tab',
      ),
    );
    await console.settle(tester);

    expect(byKey('user_create_dialog'), findsOneWidget);
    expect(find.text('Nueva Persona'), findsOneWidget);
    await console.tap(tester, 'user_form_submit');
    expect(userRow(createdUserId), findsOneWidget);
    expect(console.storage.token, 'renewed-by-another-tab');
  });

  testWidgets('a 403 with the role still there only says so', (tester) async {
    await console.openUsers(tester);
    console.users.changeFailure = const ForbiddenFailure();
    await console.tap(tester, 'user_admin_access_$anaId');
    await console.tap(tester, 'user_access_confirm');

    expect(byKey('user_access_error'), findsOneWidget);
    expect(byKey('console_nav_administration'), findsOneWidget);
  });

  testWidgets('a 403 because the role is gone: no administration left, and the '
      'assistance goes on', (tester) async {
    console.holdAssistance();
    await console.openUsers(tester);
    await console.connectAssistance(tester);
    final connections = console.realtime.connectCount;
    final currentReads = console.remoteSessions.currentCount;

    console.users
      ..listFailure = const ForbiddenFailure()
      ..changeFailure = const ForbiddenFailure();
    console.auth.checkStatusResponse = sessionWith(const [UserRole.tecnico]);
    await console.tap(tester, 'user_admin_access_$anaId');
    await console.tap(tester, 'user_access_confirm');

    expect(find.byType(LoginPage), findsNothing);
    expectNoAccounts(tester);
    expect(byKey('console_nav_administration'), findsNothing);
    expect(byKey('active_assistance_section'), findsOneWidget);
    expect(console.peers.sessions.single.isClosed, isFalse);
    expect(console.realtime.connectCount, connections);
    expect(console.remoteSessions.currentCount, currentReads);

    // The history asks with the scope of a technician.
    await console.tap(tester, 'console_nav_history');
    expect(find.textContaining('Tus asistencias'), findsOneWidget);
    expect(find.textContaining('todos los técnicos'), findsNothing);
  });

  testWidgets('no console role left at all: signed out', (tester) async {
    await console.openUsers(tester);
    console.users.changeFailure = const ForbiddenFailure();
    console.auth.checkStatusResponse = sessionWith(const [UserRole.sales]);
    await console.tap(tester, 'user_admin_access_$anaId');
    await console.tap(tester, 'user_access_confirm');

    expect(find.byType(LoginPage), findsOneWidget);
    expect(
      find.textContaining(kTechnicianConsoleAccessDeniedMessage),
      findsOneWidget,
    );
    expectNoAccounts(tester);
  });

  testWidgets('another tab takes over during an assistance: it stops here, '
      'nothing is closed in the name of the other user', (tester) async {
    console.holdAssistance();
    await console.pump(tester);
    await console.connectAssistance(tester);

    console.storage.signInFromAnotherTab(technicianSessionElsewhere);
    await console.settle(tester);

    expect(find.byType(LoginPage), findsOneWidget);
    expect(
      find.textContaining('La asistencia en curso se detuvo en esta consola.'),
      findsOneWidget,
    );
    expect(console.peers.sessions.single.isClosed, isTrue);
    expect(console.remoteSessions.closedIds, isEmpty);
    expect(console.storage.token, technicianSessionElsewhere.token);
  });
}

final technicianSessionElsewhere = buildSession(
  user: buildUser(
    id: '22222222-2222-4222-8222-222222222222',
    email: 'otro@example.com',
    fullName: 'Otra Persona',
    roles: const [UserRole.tecnico],
  ),
  token: 'another-tab-jwt',
);
