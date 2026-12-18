import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';
import 'package:remote_control_web/features/devices/domain/entities/device.dart';

import '../../../support/administration_console_harness.dart';
import '../../../support/console_test_doubles.dart';
import '../../../support/device_administration_test_doubles.dart';
import '../../../support/remote_session_test_doubles.dart';

/// WEB Prompt 39: activation codes, the user session around the dialogs, an
/// assistance in progress, and the layout at every width.
void main() {
  late AdministrationConsole console;

  setUp(() => console = AdministrationConsole());
  tearDown(() => console.dispose());

  /// The code, anywhere in the tree — on screen or not.
  Finder anyCode() => find.text('482 719', skipOffstage: false);

  group('activation code', () {
    testWidgets('is never asked for by opening the detail nor the dialog', (
      tester,
    ) async {
      await console.open(tester);
      await console.tap(tester, 'admin_open_detail_$deviceB');
      await console.tap(tester, 'detail_admin_enrollmentCode');

      expect(byKey('enrollment_code_dialog'), findsOneWidget);
      expect(byKey('enrollment_code_first_note'), findsOneWidget);
      expect(
        find.textContaining('Los códigos pendientes de este dispositivo'),
        findsOneWidget,
      );
      expect(console.administration.codesIssuedFor, isEmpty);
    });

    testWidgets('shows identifier, code and expiry; copies each', (
      tester,
    ) async {
      await console.open(tester);
      await console.choose(tester, 'enrollmentCode', id: deviceB);
      await console.tap(tester, 'enrollment_code_issue');

      expect(console.administration.codesIssuedFor, [deviceB]);
      expect(
        tester.widget<SelectableText>(byKey('enrollment_code_public_id')).data,
        '384-729-142',
      );
      expect(
        tester.widget<SelectableText>(byKey('enrollment_code_value')).data,
        '482 719',
      );
      expect(
        tester.widget<Text>(byKey('enrollment_code_expiry')).data,
        matches(r'Vence el \d\d/\d\d \d\d:\d\d · quedan (30:00|29:5\d)$'),
      );
      expect(
        find.textContaining('Abre la aplicación Asistencia remota'),
        findsOneWidget,
      );
      // Said to a screen reader too: a selectable text alone is not.
      expect(
        find.bySemanticsLabel('Código de activación: 482 719'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Identificador del dispositivo: 384-729-142'),
        findsOneWidget,
      );

      await console.tap(tester, 'enrollment_code_copy_value');
      expect(find.text('COPIADO'), findsOneWidget);
      await console.tap(tester, 'enrollment_code_copy_public_id');
      // The code as the tablet takes it: without the space.
      expect(console.copied, [secretCode, '384-729-142']);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('COPIADO'), findsNothing);
      // While it is on screen it cannot be replaced by accident.
      expect(byKey('enrollment_code_issue'), findsNothing);
    });

    testWidgets('closing forgets it; opening again starts over', (
      tester,
    ) async {
      await console.open(tester);
      await console.choose(tester, 'enrollmentCode', id: deviceB);
      await console.tap(tester, 'enrollment_code_issue');

      // A click outside must not lose a code that cannot be read again.
      await tester.tapAt(const Offset(5, 5));
      await console.settle(tester);
      expect(anyCode(), findsOneWidget);

      await console.tap(tester, 'enrollment_code_close');
      expect(anyCode(), findsNothing);

      await console.choose(tester, 'enrollmentCode', id: deviceB);
      expect(anyCode(), findsNothing);
      expect(console.administration.codesIssuedFor, hasLength(1));
    });

    testWidgets('an expired code leaves the screen', (tester) async {
      console.administration.codeLifetime = const Duration(milliseconds: 1500);
      await console.open(tester);
      await console.choose(tester, 'enrollmentCode', id: deviceB);
      await console.tap(tester, 'enrollment_code_issue');
      expect(anyCode(), findsOneWidget);

      // The wall clock is the real one, also in a widget test.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1600)),
      );
      await tester.pump(const Duration(seconds: 1));
      await console.settle(tester);

      expect(anyCode(), findsNothing);
      expect(byKey('enrollment_code_expired'), findsOneWidget);
      expect(find.text('GENERAR OTRO CÓDIGO'), findsOneWidget);
    });

    testWidgets('re-enrolling says what it revokes, and when', (tester) async {
      await console.open(tester);
      await console.tap(tester, 'admin_menu_$deviceId');
      expect(find.text('RE-ENROLAR'), findsOneWidget);
      await console.tap(tester, 'admin_enrollmentCode_$deviceId');

      expect(byKey('enrollment_code_re_enrollment_note'), findsOneWidget);
      expect(
        find.textContaining('revoca la credencial anterior'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Generarlo no interrumpe nada'),
        findsOneWidget,
      );
      expect(console.administration.codesIssuedFor, isEmpty);
    });

    testWidgets('a device disabled meanwhile takes the code with it, for good', (
      tester,
    ) async {
      await console.open(tester);
      await console.choose(tester, 'enrollmentCode', id: deviceB);
      await console.tap(tester, 'enrollment_code_issue');
      expect(byKey('enrollment_code_presence'), findsOneWidget);

      console.devices.devices = [
        console.devices.devices.first,
        buildDevice(id: deviceB, isActive: false, isOnline: false),
      ];
      console.realtime.emitDevicePresenceUpdated(deviceB);
      await console.settle(tester);

      expect(byKey('enrollment_code_device_disabled'), findsOneWidget);
      expect(anyCode(), findsNothing);

      // Enabled again, the old code does not come back: the backend refuses it.
      console.devices.devices = [
        console.devices.devices.first,
        buildDevice(id: deviceB, isOnline: false),
      ];
      console.realtime.emitDevicePresenceUpdated(deviceB);
      await console.settle(tester);
      expect(anyCode(), findsNothing);
      expect(byKey('enrollment_code_device_disabled'), findsOneWidget);

      console.administration.code = '135790';
      await console.tap(tester, 'enrollment_code_issue');
      expect(find.text('135 790'), findsOneWidget);
    });

    testWidgets('a list older than the code does not take it away', (
      tester,
    ) async {
      final active = buildDevice(id: deviceB, isOnline: false);
      List<Device> listing(Device device) => [
        console.devices.devices.first,
        device,
      ];
      await console.open(tester);
      await console.choose(tester, 'enrollmentCode', id: deviceB);
      await console.tap(tester, 'enrollment_code_issue');
      console.devices.devices = listing(
        buildDevice(id: deviceB, isActive: false, isOnline: false),
      );
      console.realtime.emitDevicePresenceUpdated(deviceB);
      await console.settle(tester);
      expect(byKey('enrollment_code_device_disabled'), findsOneWidget);

      // Somebody else enabled it, and nobody announced it: here it still looks
      // disabled when the new code is issued, and when the next read starts.
      console.devices.devices = listing(active);
      console.administration.code = '135790';
      await console.tap(tester, 'enrollment_code_issue');
      console.realtime.emitDevicePresenceUpdated(deviceId);
      await console.settle(tester);

      expect(find.text('135 790'), findsOneWidget);
    });

    testWidgets('a device disabled while its code was being issued', (
      tester,
    ) async {
      final gate = Completer<void>();
      console.administration.gate = gate.future;
      await console.open(tester);
      await console.choose(tester, 'enrollmentCode', id: deviceB);
      await console.tap(tester, 'enrollment_code_issue');

      console.devices.devices = [
        console.devices.devices.first,
        buildDevice(id: deviceB, isActive: false, isOnline: false),
      ];
      console.realtime.emitDevicePresenceUpdated(deviceB);
      await console.settle(tester);
      gate.complete();
      await console.settle(tester);

      expect(anyCode(), findsNothing);
      expect(byKey('enrollment_code_device_disabled'), findsOneWidget);
    });

    testWidgets('a code on screen is not promised to work', (tester) async {
      await console.open(tester);
      await console.choose(tester, 'enrollmentCode', id: deviceB);
      await console.tap(tester, 'enrollment_code_issue');

      expect(
        find.textContaining('Puede dejar de servir antes de vencer'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Lo que haga otro administrador'),
        findsOneWidget,
      );
    });

    testWidgets('disabling and enabling say what happens to the codes', (
      tester,
    ) async {
      await console.open(tester);
      await console.choose(tester, 'setEnabled');
      expect(
        find.textContaining('dejan de servir para siempre'),
        findsOneWidget,
      );
      await console.tap(tester, 'device_access_confirm');
      await console.choose(tester, 'setEnabled');
      expect(find.textContaining('no vuelven a servir'), findsOneWidget);
    });

    for (final (failure, text) in const [
      (ValidationFailure('Está deshabilitado.'), 'Está deshabilitado.'),
      (TooManyRequestsFailure(), 'demasiadas solicitudes'),
      (TimeoutFailure(), 'no se puede recuperar'),
      (ServerFailure(), 'no se puede recuperar'),
    ]) {
      testWidgets('${failure.runtimeType} when issuing', (tester) async {
        console.administration.failure = failure;
        await console.open(tester);
        await console.choose(tester, 'enrollmentCode', id: deviceB);
        await console.tap(tester, 'enrollment_code_issue');

        expect(
          find.descendant(
            of: byKey('enrollment_code_error'),
            matching: find.textContaining(text),
          ),
          findsOneWidget,
        );

        console.administration.failure = null;
        await console.tap(tester, 'enrollment_code_issue');
        expect(anyCode(), findsOneWidget);
      });
    }

    testWidgets('a whole activation leaves no code nor token in the log', (
      tester,
    ) async {
      final printed = <String>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add(message ?? '');
      try {
        await console.open(tester);
        await console.choose(tester, 'enrollmentCode', id: deviceB);
        await console.tap(tester, 'enrollment_code_issue');
        expect(anyCode(), findsOneWidget);
        await console.tap(tester, 'enrollment_code_copy_value');
        await console.tap(tester, 'enrollment_code_close');
        await tester.pump(const Duration(seconds: 3));
      } finally {
        debugPrint = original;
      }

      for (final secret in [
        secretCode,
        '482 719',
        'admin-jwt',
        'stored-user-jwt',
      ]) {
        expect(printed.join('\n'), isNot(contains(secret)));
      }
    });
  });

  group('the user session', () {
    testWidgets('a 401 of an operation ends it and closes the dialog', (
      tester,
    ) async {
      console.administration.failure = const AuthFailure();
      await console.open(tester);
      await console.tap(tester, 'device_admin_create');
      await console.tap(tester, 'device_form_submit');

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(console.storage.token, isNull);
    });

    testWidgets('a 403 does not', (tester) async {
      console.administration.failure = const ForbiddenFailure();
      await console.open(tester);
      await console.choose(tester, 'setEnabled');
      await console.tap(tester, 'device_access_confirm');

      expect(byKey('device_access_error'), findsOneWidget);
      expect(find.byType(LoginPage), findsNothing);
      expect(console.storage.token, isNotNull);
    });

    testWidgets('when it ends, a code on screen goes with it', (tester) async {
      await console.open(tester);
      await console.choose(tester, 'enrollmentCode', id: deviceB);
      await console.tap(tester, 'enrollment_code_issue');
      expect(anyCode(), findsOneWidget);

      // Another request of the console is answered 401: a revocation.
      console.devices.failure = const AuthFailure();
      console.realtime.emitDevicePresenceUpdated(deviceB);
      await console.settle(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(anyCode(), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('an answer that arrives afterwards changes nothing', (
      tester,
    ) async {
      final gate = Completer<void>();
      console.administration.gate = gate.future;
      await console.open(tester);
      await console.choose(tester, 'enrollmentCode', id: deviceB);
      await console.tap(tester, 'enrollment_code_issue');

      console.devices.failure = const AuthFailure();
      console.realtime.emitDevicePresenceUpdated(deviceB);
      await console.settle(tester);
      expect(find.byType(LoginPage), findsOneWidget);
      final reads = console.devices.loadCount;

      gate.complete();
      await console.settle(tester);

      expect(find.byType(LoginPage), findsOneWidget);
      expect(anyCode(), findsNothing);
      expect(console.devices.loadCount, reads);
    });
  });

  group('with an assistance in progress', () {
    bool isAssistanceIntact() =>
        console.peers.sessions.every((session) => !session.isClosed) &&
        console.renderers.created.every((renderer) => !renderer.isDisposed);

    testWidgets('creating another device unmounts nothing of it', (
      tester,
    ) async {
      console.holdAssistance();
      await console.pump(tester);
      await console.connectAssistance(tester);
      final peerCount = console.peers.sessions.length;
      final rendererCount = console.renderers.created.length;
      final currentReads = console.remoteSessions.currentCount;
      expect(peerCount, 1);

      await console.tap(tester, 'console_nav_administration');
      expect(byKey('administration_live_assistance_notice'), findsOneWidget);
      await console.tap(tester, 'device_admin_create');
      await console.type(tester, DeviceField.deviceName, 'Otra');
      await console.tap(tester, 'device_form_submit');
      await console.tap(tester, 'device_created_generate_code');
      await console.tap(tester, 'enrollment_code_close');
      await console.tap(tester, 'console_nav_history');
      await console.tap(tester, 'console_nav_administration');

      expect(console.peers.sessions, hasLength(peerCount));
      expect(console.renderers.created, hasLength(rendererCount));
      expect(isAssistanceIntact(), isTrue);
      expect(console.renderers.last.isDisplaying, isTrue);
      expect(console.remoteSessions.closedIds, isEmpty);
      expect(console.remoteSessions.currentCount, currentReads);

      await console.tap(tester, 'administration_back_to_assistance');
      expect(byKey('active_assistance_section'), findsOneWidget);
      // And the control still works.
      await console.tap(tester, 'remote_home_button');
      expect(console.peers.last.sentRemoteControlCommands, hasLength(1));
    });

    testWidgets('disabling its device warns, and the SYSTEM close ends it', (
      tester,
    ) async {
      console.holdAssistance();
      await console.open(tester);
      await console.connectAssistance(tester);
      await console.choose(tester, 'setEnabled');
      expect(byKey('device_access_own_assistance'), findsOneWidget);

      // The backend announces the close before it answers the PATCH.
      console.remoteSessions.current = null;
      console.realtime.emitRemoteSessionClosed(
        remoteSessionId,
        endedBy: 'SYSTEM',
      );
      await console.tap(tester, 'device_access_confirm');

      expect(console.peers.sessions.every((s) => s.isClosed), isTrue);
      expect(byKey('administration_live_assistance_notice'), findsNothing);
      // The backend closed it: the console does not close it again.
      expect(console.remoteSessions.closedIds, isEmpty);

      // Enabling again brings nothing back.
      final peerCount = console.peers.sessions.length;
      await console.choose(tester, 'setEnabled');
      await console.tap(tester, 'device_access_confirm');
      await console.tap(tester, 'console_nav_panel');
      expect(console.peers.sessions, hasLength(peerCount));
      expect(byKey('active_assistance_section'), findsNothing);
      expect(byKey('remote_session_finished_notice'), findsOneWidget);
    });

    testWidgets('if its notice never arrived, REST tells that it ended', (
      tester,
    ) async {
      console.holdAssistance();
      await console.open(tester);
      await console.connectAssistance(tester);
      await console.choose(tester, 'setEnabled');
      console.remoteSessions.current = null;

      await console.tap(tester, 'device_access_confirm');

      expect(byKey('administration_live_assistance_notice'), findsNothing);
      expect(console.peers.sessions.every((s) => s.isClosed), isTrue);
    });

    testWidgets('another device is another matter: no warning, no effect', (
      tester,
    ) async {
      console.holdAssistance();
      await console.open(tester);
      await console.connectAssistance(tester);
      final reads = console.remoteSessions.currentCount;

      await console.choose(tester, 'setEnabled', id: deviceB);
      expect(byKey('device_access_own_assistance'), findsNothing);
      await console.tap(tester, 'device_access_confirm');

      expect(console.remoteSessions.currentCount, reads);
      expect(byKey('administration_live_assistance_notice'), findsOneWidget);
      expect(isAssistanceIntact(), isTrue);
    });

    testWidgets(
      're-enrolling its device warns; issuing the code ends nothing',
      (tester) async {
        console.holdAssistance();
        await console.open(tester);
        await console.connectAssistance(tester);
        await console.choose(tester, 'enrollmentCode');
        expect(byKey('enrollment_code_own_assistance'), findsOneWidget);

        await console.tap(tester, 'enrollment_code_issue');
        expect(isAssistanceIntact(), isTrue);

        // The tablet used it: that is what ends the assistance.
        console.remoteSessions.current = null;
        console.realtime.emitRemoteSessionClosed(
          remoteSessionId,
          endedBy: 'SYSTEM',
        );
        await console.settle(tester);
        expect(console.peers.sessions.every((s) => s.isClosed), isTrue);
        expect(anyCode(), findsOneWidget);
      },
    );
  });

  group('layout', () {
    for (final width in const [
      1920.0,
      1440.0,
      1280.0,
      1100.0,
      900.0,
      600.0,
      420.0,
      360.0,
    ]) {
      testWidgets('nothing overflows at ${width.toInt()} px', (tester) async {
        console.devices.devices = [
          buildDevice(
            name: 'Tablet de la balanza de la tolva del silo número catorce',
            manufacturer: 'Fabricante con un nombre bastante largo',
            model: 'MODELO_LARGUISIMO_SIN_ESPACIOS_1234567890',
            lastConnectedAt: DateTime.utc(2026, 12, 18),
          ),
          buildDevice(
            id: deviceB,
            name: null,
            manufacturer: null,
            model: null,
            isActive: false,
            isOnline: false,
          ),
        ];
        await console.open(tester, size: Size(width, 800));
        expect(
          byKey(width >= 1280 ? 'device_admin_table' : 'device_admin_cards'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await console.tap(tester, 'device_admin_create');
        await console.type(tester, DeviceField.deviceName, 'x' * 101);
        expect(tester.takeException(), isNull);
        await console.type(tester, DeviceField.deviceName, 'x' * 100);
        await console.tap(tester, 'device_form_submit');
        expect(tester.takeException(), isNull);
        await console.tap(tester, 'device_created_generate_code');
        expect(anyCode(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await console.tap(tester, 'enrollment_code_close');

        await console.choose(tester, 'setEnabled');
        expect(tester.takeException(), isNull);
        await console.tap(tester, 'device_access_cancel');
        await console.choose(tester, 'enrollmentCode');
        expect(tester.takeException(), isNull);
        await console.tap(tester, 'enrollment_code_close');

        await console.tap(tester, 'admin_open_detail_$deviceId');
        expect(byKey('device_detail_administration'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
