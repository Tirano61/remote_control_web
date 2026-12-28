import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';

import '../../../support/administration_console_harness.dart';
import '../../../support/console_test_doubles.dart';
import '../../../support/device_administration_test_doubles.dart';

/// WEB Prompt 39: who finds the administration, its list, and creating, editing,
/// enabling and disabling devices.
void main() {
  late AdministrationConsole console;

  setUp(() => console = AdministrationConsole());
  tearDown(() => console.dispose());

  group('roles', () {
    testWidgets('an admin finds ADMINISTRACIÓN next to the other two', (
      tester,
    ) async {
      await console.pump(tester);

      expect(byKey('console_nav_panel'), findsOneWidget);
      expect(byKey('console_nav_history'), findsOneWidget);
      expect(find.text('ADMINISTRACIÓN'), findsOneWidget);

      await console.tap(tester, 'console_nav_administration');

      expect(byKey('administration_scroll_view'), findsOneWidget);
      expect(byKey('administration_area_devices'), findsOneWidget);
      expect(byKey('administration_area_users'), findsOneWidget);
    });

    for (final (name, roles) in [
      ('tecnico', const [UserRole.tecnico]),
      ('tecnico and sales', const [UserRole.tecnico, UserRole.sales]),
      (
        'tecnico and an unknown role',
        [UserRole.tecnico, UserRole.fromWire('superadmin')],
      ),
    ]) {
      testWidgets('$name: no trace of it, the rest as always', (tester) async {
        console.auth.checkStatusResponse = sessionWith(roles);
        await console.pump(tester);

        expect(byKey('console_nav_administration'), findsNothing);
        expect(byKey('console_nav_panel'), findsOneWidget);
        expect(byKey('console_nav_history'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('device_open_detail_$deviceId')),
        );
        await console.settle(tester);
        expect(byKey('device_detail_status'), findsOneWidget);
        expect(find.text('VOLVER AL PANEL'), findsOneWidget);
        expect(byKey('device_detail_administration'), findsNothing);
      });
    }

    testWidgets('sales alone does not even enter the console', (tester) async {
      console.auth.checkStatusResponse = sessionWith(const [UserRole.sales]);
      await console.pump(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(byKey('console_nav_administration'), findsNothing);
    });
  });

  group('list', () {
    testWidgets('every column, from the only read of the console', (
      tester,
    ) async {
      await console.pump(tester);
      final reads = console.devices.loadCount;
      await console.tap(tester, 'console_nav_administration');

      expect(console.devices.loadCount, reads);
      expect(byKey('device_admin_table'), findsOneWidget);
      for (final text in [
        'Tablet Tolva',
        '132-491-092',
        'SKY',
        'SKY_PAD10MAX',
        'HABILITADO',
        'Online',
        '18/12/2026 09:30',
        '17/12/2026 19:05',
        '1.4.8 (48)',
      ]) {
        expect(inAdminRow(deviceId, text), findsWidgets, reason: text);
      }
      expect(inAdminRow(deviceB, 'Offline'), findsOneWidget);
      expect(inAdminRow(deviceB, 'HABILITADO'), findsOneWidget);
      expect(inAdminRow(deviceB, 'No disponible'), findsNWidgets(3));
    });

    testWidgets('search and the two filters combine, and can be cleared', (
      tester,
    ) async {
      console.devices.devices = [
        ...console.devices.devices,
        buildDevice(
          id: createdDeviceId,
          name: 'Depósito',
          publicId: '555-555-555',
          isActive: false,
          isOnline: false,
        ),
      ];
      await console.open(tester);

      await console.tap(tester, 'device_admin_presence_offline');
      expect(adminRow(deviceId), findsNothing);
      expect(adminRow(deviceB), findsOneWidget);
      expect(adminRow(createdDeviceId), findsOneWidget);

      await console.tap(tester, 'device_admin_status_disabled');
      expect(adminRow(deviceB), findsNothing);
      expect(inAdminRow(createdDeviceId, 'DESHABILITADO'), findsOneWidget);
      expect(find.text('Mostrando 1 de 3 dispositivos'), findsOneWidget);

      await tester.enterText(byKey('device_admin_search'), 'tolva');
      await console.settle(tester);
      expect(byKey('device_admin_no_results'), findsOneWidget);

      await console.tap(tester, 'device_admin_clear_query');
      expect(adminRow(deviceId), findsOneWidget);
      expect(adminRow(deviceB), findsOneWidget);
      expect(adminRow(createdDeviceId), findsOneWidget);
    });

    testWidgets('no devices yet', (tester) async {
      console.devices.devices = const [];
      await console.open(tester);

      expect(byKey('device_admin_empty'), findsOneWidget);
      expect(isButtonEnabled(tester, 'device_admin_create'), isTrue);
    });

    testWidgets('a list that cannot be read can be asked for again', (
      tester,
    ) async {
      console.devices.failure = const NetworkFailure();
      await console.open(tester);
      expect(
        find.textContaining('No se pudieron cargar los dispositivos'),
        findsOneWidget,
      );

      console.devices.failure = null;
      await tester.tap(find.text('REINTENTAR').hitTestable());
      await console.settle(tester);

      expect(adminRow(deviceId), findsOneWidget);
    });

    testWidgets('a failed refresh keeps the rows and says so', (tester) async {
      await console.open(tester);
      console.devices.failure = const ServerFailure();

      await console.tap(tester, 'console_refresh_button');

      expect(byKey('device_admin_refresh_error'), findsOneWidget);
      expect(adminRow(deviceId), findsOneWidget);
    });

    testWidgets('a presence change reaches it without polling', (tester) async {
      await console.open(tester);
      final reads = console.devices.loadCount;
      await tester.pump(const Duration(minutes: 5));
      expect(console.devices.loadCount, reads);

      console.devices.devices = [
        buildDevice(name: 'Tablet Tolva', isOnline: false),
        console.devices.devices.last,
      ];
      console.realtime.emitDevicePresenceUpdated(deviceId);
      await console.settle(tester);

      expect(console.devices.loadCount, reads + 1);
      expect(inAdminRow(deviceId, 'Offline'), findsOneWidget);
      // Disconnected is not disabled.
      expect(inAdminRow(deviceId, 'HABILITADO'), findsOneWidget);
    });

    testWidgets('VER FICHA opens the detail and comes back to the list', (
      tester,
    ) async {
      await console.open(tester);
      await tester.enterText(byKey('device_admin_search'), 'bodega');
      await console.settle(tester);

      await console.tap(tester, 'admin_open_detail_$deviceB');
      expect(byKey('device_detail_administration'), findsOneWidget);
      expect(find.text('VOLVER A ADMINISTRACIÓN'), findsOneWidget);

      // It belongs to the administration: the panel shows its board.
      await console.tap(tester, 'console_nav_panel');
      expect(byKey('device_detail_administration'), findsNothing);
      expect(byKey('console_scroll_view'), findsOneWidget);
      await console.tap(tester, 'console_nav_administration');
      expect(byKey('device_detail_administration'), findsOneWidget);

      await console.tap(tester, 'device_detail_back');
      expect(adminRow(deviceB), findsOneWidget);
      expect(adminRow(deviceId), findsNothing);
    });
  });

  group('create', () {
    testWidgets('creates, shows the identifier of the backend, updates the '
        'list, and offers the code', (tester) async {
      await console.open(tester);
      await console.tap(tester, 'device_admin_create');
      expect(console.administration.callCount, 0);

      await console.type(tester, DeviceField.deviceName, '  T10A Producción ');
      await console.type(tester, DeviceField.model, 'T10A');
      await console.tap(tester, 'device_form_submit');

      expect(console.administration.created, [
        {DeviceField.deviceName: 'T10A Producción', DeviceField.model: 'T10A'},
      ]);
      expect(byKey('device_created_dialog'), findsOneWidget);
      expect(
        tester.widget<SelectableText>(byKey('device_created_public_id')).data,
        createdPublicId,
      );
      expect(adminRow(createdDeviceId), findsOneWidget);
      // No code is issued by itself.
      expect(console.administration.codesIssuedFor, isEmpty);

      await console.tap(tester, 'device_created_generate_code');
      expect(console.administration.codesIssuedFor, [createdDeviceId]);
      expect(find.text('482 719'), findsOneWidget);
    });

    testWidgets('every field is optional', (tester) async {
      await console.open(tester);
      await console.tap(tester, 'device_admin_create');

      await console.tap(tester, 'device_form_submit');

      expect(console.administration.created, [<DeviceField, String>{}]);
      expect(byKey('device_created_dialog'), findsOneWidget);
    });

    testWidgets('a value that is too long cannot be sent', (tester) async {
      await console.open(tester);
      await console.tap(tester, 'device_admin_create');

      await console.type(tester, DeviceField.androidVersion, '1' * 51);

      expect(find.text('Máximo 50 caracteres.'), findsOneWidget);
      expect(isButtonEnabled(tester, 'device_form_submit'), isFalse);

      await console.type(tester, DeviceField.androidVersion, '14');
      expect(isButtonEnabled(tester, 'device_form_submit'), isTrue);
    });

    testWidgets('while it is being sent it cannot be sent again nor closed', (
      tester,
    ) async {
      final gate = Completer<void>();
      console.administration.gate = gate.future;
      await console.open(tester);
      await console.tap(tester, 'device_admin_create');

      await tester.tap(byKey('device_form_submit'));
      // Before any frame could disable the button.
      await tester.tap(byKey('device_form_submit'));
      await console.settle(tester);

      expect(console.administration.created, hasLength(1));
      expect(isButtonEnabled(tester, 'device_form_submit'), isFalse);
      expect(isButtonEnabled(tester, 'device_form_cancel'), isFalse);
      await tester.binding.handlePopRoute();
      await console.settle(tester);
      expect(byKey('device_create_dialog'), findsOneWidget);

      gate.complete();
      await console.settle(tester);
      expect(byKey('device_created_dialog'), findsOneWidget);
      expect(console.administration.created, hasLength(1));
    });

    for (final (failure, text) in const [
      (ValidationFailure('Datos rechazados.'), 'Datos rechazados.'),
      (ForbiddenFailure(), 'No tienes permisos'),
      (ConflictFailure(), 'estado actual'),
      (TooManyRequestsFailure(), 'demasiadas solicitudes'),
      (ServerFailure(), 'podrías crearlo dos veces'),
      (TimeoutFailure(), 'podrías crearlo dos veces'),
    ]) {
      testWidgets('${failure.runtimeType}: says so, keeps what was typed and '
          'the session', (tester) async {
        console.administration.failure = failure;
        await console.open(tester);
        await console.tap(tester, 'device_admin_create');
        await console.type(tester, DeviceField.deviceName, 'Tolva 9');

        await console.tap(tester, 'device_form_submit');

        expect(
          find.descendant(
            of: byKey('device_form_error'),
            matching: find.textContaining(text),
          ),
          findsOneWidget,
        );
        expect(find.byType(LoginPage), findsNothing);
        expect(find.text('Tolva 9'), findsOneWidget);

        console.administration.failure = null;
        await console.tap(tester, 'device_form_submit');
        expect(byKey('device_created_dialog'), findsOneWidget);
      });
    }

    testWidgets('a lost answer reads the list, where the device may be', (
      tester,
    ) async {
      await console.open(tester);
      await console.tap(tester, 'device_admin_create');
      console.administration.failure = const TimeoutFailure();
      console.devices.devices = [
        buildDevice(id: createdDeviceId, name: 'Creado igual', isOnline: false),
        ...console.devices.devices,
      ];

      await console.tap(tester, 'device_form_submit');

      expect(adminRow(createdDeviceId), findsOneWidget);
    });
  });

  group('edit', () {
    testWidgets('sends what changed; list and detail follow REST', (
      tester,
    ) async {
      await console.open(tester);
      await console.choose(tester, 'edit');

      // The public id is shown, not editable; presence and diagnostics are not
      // there at all.
      final fields = tester
          .widgetList<TextField>(
            find.descendant(
              of: byKey('device_edit_dialog'),
              matching: find.byType(TextField),
            ),
          )
          .map((field) => field.controller!.text);
      expect(fields, [
        'Tablet Tolva',
        '',
        'SKY',
        'SKY_PAD10MAX',
        '14',
        '1.0.0',
      ]);
      expect(isButtonEnabled(tester, 'device_form_submit'), isFalse);

      await console.type(tester, DeviceField.deviceName, 'Tolva Sur');
      await console.tap(tester, 'device_form_submit');

      expect(console.administration.updated.single.id, deviceId);
      expect(console.administration.updated.single.changes, {
        DeviceField.deviceName: 'Tolva Sur',
      });
      expect(byKey('device_edit_dialog'), findsNothing);
      expect(inAdminRow(deviceId, 'Tolva Sur'), findsWidgets);
      expect(find.textContaining('Cambios guardados'), findsOneWidget);

      await console.tap(tester, 'admin_open_detail_$deviceId');
      expect(
        tester.widget<Text>(byKey('device_detail_name')).data,
        'Tolva Sur',
      );
    });

    testWidgets('a registered value cannot be emptied', (tester) async {
      await console.open(tester);
      await console.choose(tester, 'edit');

      await console.type(tester, DeviceField.deviceName, '');

      expect(find.textContaining('no permite dejar vacío'), findsOneWidget);
      expect(isButtonEnabled(tester, 'device_form_submit'), isFalse);
    });

    testWidgets('a device that is gone: says so and reads the list', (
      tester,
    ) async {
      await console.open(tester);
      await console.choose(tester, 'edit');
      console.administration.failure = const NotFoundFailure('Ya no existe.');
      console.devices.devices = [console.devices.devices.last];

      await console.type(tester, DeviceField.deviceName, 'x');
      await console.tap(tester, 'device_form_submit');

      expect(find.textContaining('Ya no existe.'), findsOneWidget);
      expect(adminRow(deviceId), findsNothing);
    });
  });

  group('enable and disable', () {
    testWidgets('disabling asks first, then the list says it', (tester) async {
      await console.open(tester);
      await console.choose(tester, 'setEnabled');

      expect(byKey('device_disable_dialog'), findsOneWidget);
      expect(
        find.textContaining('no puede volver a autenticarse'),
        findsOneWidget,
      );
      expect(find.textContaining('el servidor la finaliza'), findsOneWidget);
      expect(byKey('device_access_own_assistance'), findsNothing);

      await console.tap(tester, 'device_access_cancel');
      expect(console.administration.callCount, 0);

      await console.choose(tester, 'setEnabled');
      await console.tap(tester, 'device_access_confirm');

      expect(console.administration.accessChanges, [
        (id: deviceId, enabled: false),
      ]);
      expect(inAdminRow(deviceId, 'DESHABILITADO'), findsOneWidget);
      expect(inAdminRow(deviceId, 'Offline'), findsOneWidget);
      expect(find.text('Tablet Tolva quedó deshabilitado.'), findsOneWidget);
    });

    testWidgets('it is confirmed even when a filter takes its row away', (
      tester,
    ) async {
      await console.open(tester);
      await console.tap(tester, 'device_admin_status_enabled');

      await console.choose(tester, 'setEnabled');
      await console.tap(tester, 'device_access_confirm');

      expect(adminRow(deviceId), findsNothing);
      expect(find.text('Tablet Tolva quedó deshabilitado.'), findsOneWidget);
    });

    testWidgets('enabling promises no more than the contract', (tester) async {
      console.devices.devices = [
        buildDevice(isActive: false, isOnline: false),
        console.devices.devices.last,
      ];
      await console.open(tester);
      await console.choose(tester, 'setEnabled');

      expect(byKey('device_enable_dialog'), findsOneWidget);
      expect(
        find.textContaining('hace falta un código de activación'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Las asistencias anteriores siguen finalizadas'),
        findsOneWidget,
      );

      await console.tap(tester, 'device_access_confirm');
      expect(console.administration.accessChanges, [
        (id: deviceId, enabled: true),
      ]);
      expect(inAdminRow(deviceId, 'HABILITADO'), findsOneWidget);
      // Enabled is not connected.
      expect(inAdminRow(deviceId, 'Offline'), findsOneWidget);
    });

    testWidgets('a disabled device is not offered a code', (tester) async {
      console.devices.devices = [buildDevice(isActive: false, isOnline: false)];
      await console.open(tester);

      await console.tap(tester, 'admin_menu_$deviceId');
      expect(
        tester
            .widget<MenuItemButton>(byKey('admin_enrollmentCode_$deviceId'))
            .enabled,
        isFalse,
      );
      await console.tap(tester, 'admin_menu_$deviceId');

      await console.tap(tester, 'admin_open_detail_$deviceId');
      expect(isButtonEnabled(tester, 'detail_admin_enrollmentCode'), isFalse);
      expect(isButtonEnabled(tester, 'detail_admin_setEnabled'), isTrue);
    });

    testWidgets('a lost answer: nothing is claimed, REST tells', (
      tester,
    ) async {
      await console.open(tester);
      await console.choose(tester, 'setEnabled');
      console.administration.failure = const NetworkFailure();
      // It did reach the backend.
      console.devices.devices = [
        buildDevice(isActive: false, isOnline: false),
        console.devices.devices.last,
      ];

      await console.tap(tester, 'device_access_confirm');

      expect(
        find.textContaining('No se sabe si el cambio se aplicó'),
        findsOneWidget,
      );
      expect(inAdminRow(deviceId, 'DESHABILITADO'), findsOneWidget);
    });
  });
}
