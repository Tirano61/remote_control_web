import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'administration_console_harness.dart';
import 'user_administration_test_doubles.dart';

Finder userRow(String id) => find.byKey(ValueKey('user_admin_row_$id'));

Finder inUserRow(String id, String text) =>
    find.descendant(of: userRow(id), matching: find.text(text));

/// Opens NUEVO USUARIO from the beginning.
Future<void> openUserForm(
  WidgetTester tester,
  AdministrationConsole console,
) async {
  await console.openUsers(tester);
  await console.tap(tester, 'user_admin_create');
  expect(byKey('user_create_dialog'), findsOneWidget);
}

Future<void> fillUserForm(
  WidgetTester tester, {
  String fullName = 'Nueva Persona',
  String email = 'nueva@example.com',
  String password = secretPassword,
  String? confirmation,
}) async {
  for (final (key, text) in [
    ('user_form_full_name', fullName),
    ('user_form_email', email),
    ('user_form_password', password),
    ('user_form_confirmation', confirmation ?? password),
  ]) {
    await tester.enterText(byKey(key), text);
    await tester.pump();
  }
}
