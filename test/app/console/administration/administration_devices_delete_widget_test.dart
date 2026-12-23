import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/presentation/bloc/user_session/user_session_bloc.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/device_administration/domain/failures/device_administration_failures.dart';
import 'package:remote_control_web/features/support/domain/entities/support_request_status.dart';

import '../../../support/administration_console_harness.dart';
import '../../../support/auth_test_doubles.dart';
import '../../../support/console_test_doubles.dart';

/// ELIMINAR DISPOSITIVO: who has it, what the confirmation says, every answer of
/// `DELETE /devices/:id`, the session changing under it, and the list after it.
void main() {
  late AdministrationConsole console;

  setUp(() => console = AdministrationConsole());
  tearDown(() => console.dispose());

  /// Opens the confirmation of the first device from its row.
  Future<void> openDelete(
    WidgetTester tester, {
    String id = deviceId,
    Size size = const Size(1600, 1300),
  }) async {
    await console.open(tester, size: size);
    await console.choose(tester, 'delete', id: id);
    expect(byKey('device_delete_dialog'), findsOneWidget);
  }

  /// Whether the keyboard focus is inside the widget with [key].
  bool focusIsIn(String key) {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    var found = context.widget.key == Key(key);
    context.visitAncestorElements((element) {
      found = found || element.widget.key == Key(key);
      return !found;
    });
    return found;
  }

  Finder inDialog(String text) => find.descendant(
    of: byKey('device_delete_dialog'),
    matching: find.textContaining(text),
  );

  group('who has it', () {
    testWidgets('an admin: in the menu of each row, after the other actions, '
        'which stay', (tester) async {
      await console.open(tester);
      await console.tap(tester, 'admin_menu_$deviceId');

      for (final action in ['edit', 'enrollmentCode', 'setEnabled']) {
        expect(
          tester
              .widget<MenuItemButton>(byKey('admin_${action}_$deviceId'))
              .enabled,
          isTrue,
          reason: action,
        );
      }
      final delete = byKey('admin_delete_$deviceId');
      expect(tester.widget<MenuItemButton>(delete).enabled, isTrue);
      expect(
        find.descendant(
          of: delete,
          matching: find.text('ELIMINAR DISPOSITIVO'),
        ),
        findsOneWidget,
      );
      // Last, and set apart.
      expect(
        tester.getTopLeft(delete).dy,
        greaterThan(tester.getTopLeft(byKey('admin_setEnabled_$deviceId')).dy),
      );
    });

    testWidgets('also a disabled device, and from its detail', (tester) async {
      console.devices.devices = [buildDevice(isActive: false, isOnline: false)];
      await console.open(tester);
      await console.tap(tester, 'admin_open_detail_$deviceId');

      expect(isButtonEnabled(tester, 'detail_admin_delete'), isTrue);
      expect(isButtonEnabled(tester, 'detail_admin_edit'), isTrue);
      expect(isButtonEnabled(tester, 'detail_admin_setEnabled'), isTrue);
    });

    testWidgets('a technician: nowhere', (tester) async {
      console.auth.checkStatusResponse = sessionWith(const [UserRole.tecnico]);
      await console.pump(tester);
      await tester.tap(
        find.byKey(const ValueKey('device_open_detail_$deviceId')),
      );
      await console.settle(tester);

      expect(
        find.text('ELIMINAR DISPOSITIVO', skipOffstage: false),
        findsNothing,
      );
      expect(byKey('console_nav_administration'), findsNothing);
      expect(console.administration.deletions, isEmpty);
    });
  });

  group('the confirmation', () {
    testWidgets('names the device and says what the backend does', (
      tester,
    ) async {
      await openDelete(tester);

      expect(find.text('¿Eliminar el dispositivo?'), findsOneWidget);
      expect(inDialog('Tablet Tolva'), findsOneWidget);
      expect(inDialog('Identificador: 132-491-092'), findsOneWidget);
      expect(inDialog('Es definitivo'), findsOneWidget);
      for (final fact in [
        'La tablet se desconecta en el momento',
        'dejan de servir para siempre',
        'Sus solicitudes de asistencia abiertas se cancelan',
        'Su identificador no se asigna nunca a otro dispositivo',
        'Su historial se conserva',
        'con un código nuevo',
        'DESHABILITAR',
        'RE-ENROLAR',
      ]) {
        expect(inDialog(fact), findsOneWidget, reason: fact);
      }
      expect(byKey('device_delete_own_assistance'), findsNothing);
      expect(console.administration.deletions, isEmpty);
    });

    testWidgets('a device without a name says so, and its identifier', (
      tester,
    ) async {
      console.devices.devices = [buildDevice(name: null)];
      await openDelete(tester);

      expect(inDialog('Sin nombre'), findsOneWidget);
      expect(inDialog('Identificador: 132-491-092'), findsOneWidget);
    });

    testWidgets('CANCELAR: nothing sent, nothing changed', (tester) async {
      await openDelete(tester);
      final reads = console.devices.loadCount;

      await console.tap(tester, 'device_delete_cancel');

      expect(byKey('device_delete_dialog'), findsNothing);
      expect(console.administration.deletions, isEmpty);
      expect(adminRow(deviceId), findsOneWidget);
      expect(console.devices.loadCount, reads);
    });

    testWidgets('with the keyboard: CANCELAR comes first, and the deletion '
        'is sent with Enter only from its own button', (tester) async {
      await openDelete(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(focusIsIn('device_delete_cancel'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(focusIsIn('device_delete_confirm'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await console.settle(tester);

      expect(console.administration.deletions, [deviceId]);
      expect(byKey('device_delete_dialog'), findsNothing);
    });
  });

  group('deleted', () {
    testWidgets('one request; the dialog closes, says so, and the list and the '
        'requests are read again without it', (tester) async {
      await openDelete(tester);
      final reads = console.devices.loadCount;
      final requestReads = console.supportRequests.loadCount;

      await console.tap(tester, 'device_delete_confirm');

      expect(console.administration.deletions, [deviceId]);
      expect(byKey('device_delete_dialog'), findsNothing);
      expect(
        find.text('Se eliminó Tablet Tolva (132-491-092).'),
        findsOneWidget,
      );
      expect(console.devices.loadCount, reads + 1);
      expect(console.supportRequests.loadCount, requestReads + 1);
      expect(adminRow(deviceId), findsNothing);
      expect(adminRow(deviceB), findsOneWidget);
    });

    testWidgets('a double click, Enter or a key held down: one request, and '
        'the dialog cannot be closed meanwhile', (tester) async {
      final gate = Completer<void>();
      console.administration.gate = gate.future;
      await openDelete(tester);

      await tester.tap(byKey('device_delete_confirm'));
      await tester.pump();
      await tester.tap(byKey('device_delete_confirm'), warnIfMissed: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await console.settle(tester);

      expect(console.administration.deletions, hasLength(1));
      expect(byKey('device_delete_dialog'), findsOneWidget);
      expect(isButtonEnabled(tester, 'device_delete_cancel'), isFalse);
      expect(isButtonEnabled(tester, 'device_delete_confirm'), isFalse);

      gate.complete();
      await console.settle(tester);
      expect(byKey('device_delete_dialog'), findsNothing);
      expect(console.administration.deletions, hasLength(1));
    });

    testWidgets('from the detail: back to the administration, without it', (
      tester,
    ) async {
      await console.open(tester);
      await console.tap(tester, 'admin_open_detail_$deviceId');
      await console.tap(tester, 'detail_admin_delete');
      await console.tap(tester, 'device_delete_confirm');

      expect(byKey('device_detail_administration'), findsNothing);
      expect(find.text('VOLVER A ADMINISTRACIÓN'), findsNothing);
      expect(adminRow(deviceId), findsNothing);
      expect(adminRow(deviceB), findsOneWidget);
      expect(
        find.text('Se eliminó Tablet Tolva (132-491-092).'),
        findsOneWidget,
      );
    });
  });

  group('an assistance', () {
    testWidgets('of this user on the device: the reason is shown and nothing '
        'can be sent', (tester) async {
      console.holdAssistance();
      await console.pump(tester);
      await console.connectAssistance(tester);
      await console.tap(tester, 'console_nav_administration');
      await console.choose(tester, 'delete');

      expect(byKey('device_delete_own_assistance'), findsOneWidget);
      expect(
        inDialog('el servidor no elimina un dispositivo mientras tiene una'),
        findsOneWidget,
      );
      expect(isButtonEnabled(tester, 'device_delete_confirm'), isFalse);
      await tester.tap(byKey('device_delete_confirm'), warnIfMissed: false);
      await console.settle(tester);
      expect(console.administration.deletions, isEmpty);
      // The assistance goes on.
      expect(console.peers.sessions.single.isClosed, isFalse);
    });

    testWidgets('another technician holds a request: said, and the backend '
        'decides', (tester) async {
      console.supportRequests.requests = [
        buildSupportRequest(
          status: SupportRequestStatus.accepted,
          technician: '99999999-2222-4333-8444-555555555555',
        ),
      ];
      await openDelete(tester);

      expect(byKey('device_delete_other_technician'), findsOneWidget);
      expect(isButtonEnabled(tester, 'device_delete_confirm'), isTrue);
    });

    testWidgets('409 DEVICE_ACTIVE_ASSISTANCE: the reason, nothing deleted, '
        'and it can be repeated once it ends', (tester) async {
      await openDelete(tester);
      final reads = console.devices.loadCount;
      console.administration.failure = const DeviceActiveAssistanceFailure();

      await console.tap(tester, 'device_delete_confirm');

      expect(byKey('device_delete_error'), findsOneWidget);
      expect(inDialog('asistencia remota en curso'), findsOneWidget);
      expect(inDialog('tuya o de otro técnico'), findsOneWidget);
      expect(adminRow(deviceId), findsOneWidget);
      expect(console.devices.loadCount, reads + 1);

      console.administration.failure = null;
      await console.tap(tester, 'device_delete_confirm');
      expect(byKey('device_delete_dialog'), findsNothing);
      expect(console.administration.deletions, hasLength(2));
      expect(adminRow(deviceId), findsNothing);
    });
  });

  group('errors', () {
    testWidgets('404: another administrator deleted it — nothing to repeat, '
        'the list read again', (tester) async {
      await openDelete(tester);
      // Deleted elsewhere, before this request.
      console.devices.devices = [console.devices.devices.last];

      await console.tap(tester, 'device_delete_confirm');

      expect(inDialog('otro administrador'), findsOneWidget);
      expect(inDialog('El listado se actualizó.'), findsOneWidget);
      expect(byKey('device_delete_confirm'), findsNothing);
      expect(find.text('CERRAR'), findsOneWidget);
      await console.tap(tester, 'device_delete_cancel');
      expect(adminRow(deviceId), findsNothing);
      expect(console.administration.deletions, hasLength(1));
    });

    testWidgets('400: said, nothing deleted', (tester) async {
      await openDelete(tester);
      console.administration.failure = const ValidationFailure(
        'El servidor rechazó el identificador del dispositivo y no lo eliminó.',
      );

      await console.tap(tester, 'device_delete_confirm');

      expect(inDialog('no lo eliminó'), findsOneWidget);
      expect(adminRow(deviceId), findsOneWidget);
    });

    testWidgets('401: the login page, and nothing of the dialog', (
      tester,
    ) async {
      await openDelete(tester);
      console.administration.failure = const AuthFailure();

      await console.tap(tester, 'device_delete_confirm');

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Tablet Tolva', skipOffstage: false), findsNothing);
    });

    testWidgets('403: said; the backend is asked who the user is, and the '
        'session goes on', (tester) async {
      await openDelete(tester);
      final asked = console.auth.checkStatusTokens.length;
      console.administration.failure = const ForbiddenFailure(
        'El servidor no te autoriza a administrar dispositivos.',
      );

      await console.tap(tester, 'device_delete_confirm');

      expect(inDialog('no te autoriza'), findsOneWidget);
      expect(console.auth.checkStatusTokens, hasLength(asked + 1));
      expect(find.byType(LoginPage), findsNothing);
      expect(byKey('console_nav_administration'), findsOneWidget);
    });

    testWidgets('429: said, nothing applied, nothing read again', (
      tester,
    ) async {
      await openDelete(tester);
      final reads = console.devices.loadCount;
      console.administration.failure = const TooManyRequestsFailure();

      await console.tap(tester, 'device_delete_confirm');

      expect(inDialog('demasiadas solicitudes'), findsOneWidget);
      expect(console.devices.loadCount, reads);
      expect(isButtonEnabled(tester, 'device_delete_confirm'), isTrue);
    });

    testWidgets('500 DEVICE_REVOCATION_INCOMPLETE: it IS deleted; REPETIR '
        'completes it, and the 404 that follows ends it', (tester) async {
      await openDelete(tester);
      console.administration
        ..failure = const DeviceRevocationIncompleteFailure()
        ..isAnswerLost = true;

      await console.tap(tester, 'device_delete_confirm');

      expect(inDialog('quedó eliminado'), findsOneWidget);
      expect(find.text('REPETIR ELIMINACIÓN'), findsOneWidget);
      expect(adminRow(deviceId), findsNothing);

      console.administration
        ..failure = null
        ..isAnswerLost = false;
      await console.tap(tester, 'device_delete_confirm');

      expect(byKey('device_delete_dialog'), findsNothing);
      expect(
        find.text('Se eliminó Tablet Tolva (132-491-092).'),
        findsOneWidget,
      );
      expect(console.administration.deletions, hasLength(2));
    });
  });

  group('the answer is lost', () {
    testWidgets('it was applied: the list says so, and nothing is sent again', (
      tester,
    ) async {
      await openDelete(tester);
      console.administration
        ..failure = const NetworkFailure()
        ..isAnswerLost = true;

      await console.tap(tester, 'device_delete_confirm');

      expect(byKey('device_delete_dialog'), findsNothing);
      expect(
        find.textContaining(
          'No llegó la respuesta del servidor, pero Tablet Tolva '
          '(132-491-092) ya no figura en el listado: quedó eliminado.',
        ),
        findsOneWidget,
      );
      expect(console.administration.deletions, hasLength(1));
      expect(adminRow(deviceId), findsNothing);
    });

    testWidgets('it was not: the list is read first, and only then may it be '
        'tried again', (tester) async {
      final listGate = Completer<void>();
      await openDelete(tester);
      final reads = console.devices.loadCount;
      console.administration.failure = const TimeoutFailure();
      console.devices.loadGate = listGate.future;

      await console.tap(tester, 'device_delete_confirm');

      expect(byKey('device_delete_checking'), findsOneWidget);
      expect(inDialog('No se sabe si se eliminó'), findsOneWidget);
      expect(byKey('device_delete_confirm'), findsNothing);
      expect(isButtonEnabled(tester, 'device_delete_check'), isFalse);

      listGate.complete();
      await console.settle(tester);

      expect(byKey('device_delete_still_listed'), findsOneWidget);
      expect(
        inDialog('Sigue en el listado, así que no se eliminó'),
        findsOneWidget,
      );
      expect(console.devices.loadCount, greaterThan(reads));
      expect(console.administration.deletions, hasLength(1));

      console
        ..administration.failure = null
        ..devices.loadGate = null;
      await console.tap(tester, 'device_delete_confirm');
      expect(byKey('device_delete_dialog'), findsNothing);
      expect(console.administration.deletions, hasLength(2));
    });

    testWidgets('the list cannot be read either: only COMPROBAR DE NUEVO, '
        'never the deletion', (tester) async {
      await openDelete(tester);
      console.administration.failure = const ServerFailure();
      console.devices.failure = const NetworkFailure();

      await console.tap(tester, 'device_delete_confirm');

      expect(byKey('device_delete_check_failed'), findsOneWidget);
      expect(byKey('device_delete_confirm'), findsNothing);
      expect(isButtonEnabled(tester, 'device_delete_check'), isTrue);
      expect(find.text('CERRAR'), findsOneWidget);

      console.devices.failure = null;
      await console.tap(tester, 'device_delete_check');

      expect(byKey('device_delete_still_listed'), findsOneWidget);
      expect(console.administration.deletions, hasLength(1));
    });
  });

  group('the session changes', () {
    testWidgets('signed out in another tab with the dialog open: nothing of '
        'it is left', (tester) async {
      await openDelete(tester);

      console.storage.signOutFromAnotherTab();
      await console.settle(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(console.administration.deletions, isEmpty);
    });

    testWidgets('another account signs in while the deletion is on its way: '
        'its answer touches nothing, and the new session is left alone', (
      tester,
    ) async {
      final gate = Completer<void>();
      console.administration.gate = gate.future;
      await openDelete(tester);
      await tester.tap(byKey('device_delete_confirm'));
      await tester.pump();
      final reads = console.devices.loadCount;

      console.storage.signInFromAnotherTab(_somebodyElse);
      await console.settle(tester);
      gate.complete();
      await console.settle(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.textContaining(kReplacedInAnotherTabNotice), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(console.devices.loadCount, reads);
      expect(console.storage.token, _somebodyElse.token);
    });
  });

  group('layout and accessibility', () {
    for (final width in const [1920.0, 1024.0, 768.0, 420.0, 360.0]) {
      testWidgets('nothing overflows at ${width.toInt()} px', (tester) async {
        await openDelete(tester, size: Size(width, 760));
        expect(tester.takeException(), isNull);

        console.administration.failure = const DeviceActiveAssistanceFailure();
        await console.tap(tester, 'device_delete_confirm');
        expect(byKey('device_delete_error'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await console.tap(tester, 'device_delete_cancel');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('every control has a name, the contrast is enough, and what '
        'happens is announced', (tester) async {
      final semantics = tester.ensureSemantics();
      await openDelete(tester);

      expect(find.bySemanticsLabel('ELIMINAR DISPOSITIVO'), findsOneWidget);
      expect(find.bySemanticsLabel('CANCELAR'), findsOneWidget);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      console.administration.failure = const DeviceActiveAssistanceFailure();
      await console.tap(tester, 'device_delete_confirm');
      expect(
        find.ancestor(
          of: byKey('device_delete_error'),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.liveRegion == true,
          ),
        ),
        findsOneWidget,
      );
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    });
  });
}

final _somebodyElse = buildSession(
  user: buildUser(
    id: '22222222-2222-4222-8222-222222222222',
    email: 'otro@example.com',
    fullName: 'Otra Persona',
    roles: const [UserRole.admin],
  ),
  token: 'another-tab-jwt',
);
