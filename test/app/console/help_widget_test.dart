import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';
import 'package:remote_control_web/features/help/data/help_catalog.dart';
import 'package:remote_control_web/features/help/domain/entities/help_guide.dart';
import 'package:remote_control_web/features/help/presentation/widgets/help_screenshot.dart';

import '../../support/administration_console_harness.dart';
import '../../support/auth_test_doubles.dart';
import '../../support/console_test_doubles.dart';

/// WEB Prompt 44: the help of the console and its device onboarding guides.
void main() {
  late AdministrationConsole console;

  setUp(() => console = AdministrationConsole());
  tearDown(() => console.dispose());

  void signInAsTechnician() =>
      console.auth.checkStatusResponse = sessionWith(const [UserRole.tecnico]);

  Finder helpView() => byKey('help_scroll_view');

  Finder inHelp(Finder finder) =>
      find.descendant(of: helpView(), matching: finder);

  String guideTitle(WidgetTester tester) =>
      tester.widget<Text>(byKey('help_guide_title')).data!;

  String backLabel(WidgetTester tester) {
    final button = tester.widget<TextButton>(byKey('help_back'));
    final label = find.descendant(
      of: byKey('help_back'),
      matching: find.byType(Text),
    );
    expect(button.onPressed, isNotNull);
    return tester.widget<Text>(label).data!;
  }

  /// What the console has asked the backend, of every kind.
  List<int> requestCounts() => [
    console.devices.loadCount,
    console.devices.loadDeviceCount,
    console.supportRequests.loadCount,
    console.history.requests.length,
    console.users.listRequests.length,
    console.users.changeCount,
    console.administration.callCount,
    console.remoteSessions.currentCount,
    console.auth.checkStatusTokens.length,
    console.auth.loginCalls.length,
    console.realtime.connectCount,
  ];

  Future<void> openHelp(WidgetTester tester) =>
      console.tap(tester, 'console_nav_help');

  group('A, B, F: every role opens it', () {
    testWidgets('A. an administrator opens AYUDA from the header', (
      tester,
    ) async {
      await console.pump(tester);
      await openHelp(tester);

      expect(helpView(), findsOneWidget);
      expect(byKey('console_scroll_view'), findsNothing);
      expect(guideTitle(tester), 'Agregar una balanza nueva');
      expect(byKey('help_permissions_administrator'), findsOneWidget);
      expect(byKey('help_permissions_technician'), findsNothing);
      // The two steps of an administrator are marked, and nothing more is
      // said to whoever already is one.
      expect(byKey('help_admin_required'), findsNWidgets(2));
      expect(byKey('help_admin_required_note'), findsNothing);
      expect(backLabel(tester), 'VOLVER AL PANEL');
      expect(tester.takeException(), isNull);
    });

    testWidgets('B, F. a technician opens it, and reads that an administrator '
        'creates devices and codes', (tester) async {
      signInAsTechnician();
      await console.pump(tester);
      expect(byKey('console_nav_administration'), findsNothing);
      expect(byKey('console_nav_help'), findsOneWidget);

      await openHelp(tester);

      expect(guideTitle(tester), 'Agregar una balanza nueva');
      expect(byKey('help_permissions_technician'), findsOneWidget);
      expect(byKey('help_permissions_administrator'), findsNothing);
      expect(
        inHelp(
          find.textContaining(
            'Crear dispositivos, generar códigos de activación, re-enrolar '
            'tablets y eliminar balanzas requiere una cuenta administradora',
          ),
        ),
        findsOneWidget,
      );
      expect(byKey('help_admin_required'), findsNWidgets(2));
      expect(byKey('help_admin_required_note'), findsNWidgets(2));
      expect(
        inHelp(find.textContaining('pide a un administrador que lo haga')),
        findsNWidgets(2),
      );
    });

    testWidgets('B. the help grants nothing: its only buttons move around', (
      tester,
    ) async {
      signInAsTechnician();
      await console.pump(tester);
      await openHelp(tester);

      final buttons = inHelp(
        find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
      ).evaluate();
      expect(buttons.map((element) => element.widget.key), [
        const Key('help_back'),
      ]);
      // Besides it, only the list of guides takes a tap.
      expect(inHelp(find.byType(ListTile)), findsNWidgets(4));
      expect(byKey('device_admin_create'), findsNothing);
      expect(byKey('enrollment_code_dialog'), findsNothing);
      expect(console.administration.callCount, 0);
    });
  });

  group('C, D, E: the guides', () {
    testWidgets('C. creating the device: the button and every real field', (
      tester,
    ) async {
      await console.pump(tester);
      await openHelp(tester);

      expect(
        inHelp(find.textContaining('Pulsa NUEVO DISPOSITIVO')),
        findsOneWidget,
      );
      expect(
        inHelp(find.textContaining('pulsa CREAR DISPOSITIVO')),
        findsOneWidget,
      );
      for (final field in DeviceField.values) {
        expect(inHelp(find.text(field.label)), findsOneWidget);
      }
      expect(
        inHelp(find.textContaining('Dura 30 minutos desde que se genera')),
        findsOneWidget,
      );
      expect(inHelp(find.text('Sirve una sola vez.')), findsOneWidget);
    });

    testWidgets('D. activating on Android, with its real names', (
      tester,
    ) async {
      await console.pump(tester);
      await openHelp(tester);

      for (final text in [
        'Abre Asistencia remota en la tablet. Muestra la pantalla Activar '
            'dispositivo.',
        'En Identificador del dispositivo, escribe el identificador',
        'En Código de activación, escribe los 6 dígitos',
        'Pulsa Activar.',
        'CONEXIÓN dice Conectado',
        'En Apps descargadas, toca Control remoto de asistencia',
        'Activa Usar Control remoto de asistencia',
        'pulsa Permitir',
        'DEV Control remoto de asistencia',
      ]) {
        expect(inHelp(find.textContaining(text)), findsWidgets, reason: text);
      }
    });

    testWidgets('E. re-enrolling: its own guide, with the warning first', (
      tester,
    ) async {
      await console.pump(tester);
      await openHelp(tester);
      await console.tap(tester, 'help_guide_menu_reEnrollTablet');

      expect(guideTitle(tester), 'Re-enrolar una tablet');
      expect(byKey('help_guide_reEnrollTablet'), findsOneWidget);
      expect(byKey('help_guide_addScale'), findsNothing);
      final warning = tester.getTopLeft(byKey('help_section_reEnrollTablet_2'));
      final steps = tester.getTopLeft(byKey('help_section_reEnrollTablet_3'));
      expect(warning.dy, lessThan(steps.dy));
      expect(
        find.descendant(
          of: byKey('help_section_reEnrollTablet_2'),
          matching: find.textContaining('cualquier asistencia abierta'),
        ),
        findsOneWidget,
      );

      await console.tap(tester, 'help_guide_menu_troubleshooting');
      expect(guideTitle(tester), 'Solución de problemas');
      expect(byKey('help_category_captureConsent'), findsOneWidget);
      expect(byKey('help_category_connection'), findsNWidgets(2));
    });
  });

  group('screenshots', () {
    HelpImage imageOf(String name) => HelpCatalog.addScale.sections
        .expand((section) => section.blocks)
        .whereType<HelpImage>()
        .firstWhere((image) => image.asset.endsWith('/$name.webp'));

    testWidgets('drawn with the proportions of the file, as wide as its kind', (
      tester,
    ) async {
      await console.pump(tester);
      await openHelp(tester);

      for (final name in ['tablet-aviso', 'web-01-administracion']) {
        final image = imageOf(name);
        final finder = find.byKey(HelpScreenshot.keyOf(image));
        await tester.ensureVisible(finder);
        await console.settle(tester);
        final size = tester.getSize(finder);
        expect(
          size.width,
          lessThanOrEqualTo(HelpScreenshot.maxWidthOf(image.kind)),
        );
        // Its frame takes two pixels.
        expect(
          (size.width - 2) / (size.height - 2),
          closeTo(image.width / image.height, 0.02),
          reason: name,
        );
      }
      expect(byKey('help_image_missing'), findsNothing);
    });

    testWidgets('a file of the bundle that decodes', (tester) async {
      await console.pump(tester);
      await openHelp(tester);
      final context = tester.element(helpView());
      final image = imageOf('tablet-servicio');
      Object? failure;
      await tester.runAsync(
        () => precacheImage(
          AssetImage(image.asset),
          context,
          onError: (error, _) => failure = error,
        ),
      );
      expect(failure, isNull);
    });

    testWidgets('pressing one shows it larger, CERRAR and Escape close it', (
      tester,
    ) async {
      await console.pump(tester);
      await openHelp(tester);
      final image = imageOf('tablet-servicio');
      final finder = find.byKey(HelpScreenshot.keyOf(image));
      await tester.ensureVisible(finder);
      await console.settle(tester);

      await tester.tap(finder);
      await console.settle(tester);
      expect(byKey('help_image_dialog'), findsOneWidget);
      expect(
        find.descendant(
          of: byKey('help_image_dialog'),
          matching: find.byType(InteractiveViewer),
        ),
        findsOneWidget,
      );
      await console.tap(tester, 'help_image_close');
      expect(byKey('help_image_dialog'), findsNothing);

      await tester.tap(finder);
      await console.settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await console.settle(tester);
      expect(byKey('help_image_dialog'), findsNothing);
      expect(helpView(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a screen reader reads what each one shows', (tester) async {
      final semantics = tester.ensureSemantics();
      await console.pump(tester);
      await openHelp(tester);
      final image = imageOf('tablet-buscar-app');
      expect(
        find.bySemanticsLabel('Ampliar captura. ${image.description}'),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });

  group('G, H: from the devices, and back', () {
    testWidgets('G. AYUDA of the panel opens the guide on adding a scale', (
      tester,
    ) async {
      signInAsTechnician();
      await console.pump(tester);
      await openHelp(tester);
      await console.tap(tester, 'help_guide_menu_troubleshooting');
      await console.tap(tester, 'help_back');

      await console.tap(tester, 'device_board_help');

      expect(helpView(), findsOneWidget);
      expect(guideTitle(tester), 'Agregar una balanza nueva');
      expect(backLabel(tester), 'VOLVER AL PANEL');
    });

    testWidgets('G, H. AYUDA of the administration, and back to it as it was '
        'left', (tester) async {
      await console.open(tester);
      await tester.enterText(byKey('device_admin_search'), 'Bodega');
      await console.settle(tester);
      await console.tap(tester, 'device_admin_presence_offline');
      expect(adminRow(deviceB), findsOneWidget);
      expect(adminRow(deviceId), findsNothing);

      await console.tap(tester, 'device_admin_help');
      expect(guideTitle(tester), 'Agregar una balanza nueva');
      expect(backLabel(tester), 'VOLVER A ADMINISTRACIÓN');

      await console.tap(tester, 'help_back');
      expect(helpView(), findsNothing);
      expect(byKey('device_admin_section'), findsOneWidget);
      expect(
        tester.widget<TextField>(byKey('device_admin_search')).controller!.text,
        'Bodega',
      );
      expect(
        tester
            .widget<ChoiceChip>(byKey('device_admin_presence_offline'))
            .selected,
        isTrue,
      );
      expect(adminRow(deviceB), findsOneWidget);
      expect(adminRow(deviceId), findsNothing);
    });

    testWidgets('H. the assistance goes on behind the help, untouched', (
      tester,
    ) async {
      console.holdAssistance();
      await console.pump(tester);
      await console.connectAssistance(tester);
      final before = requestCounts();

      await openHelp(tester);
      expect(byKey('help_live_assistance_notice'), findsOneWidget);
      await console.tap(tester, 'help_guide_menu_reEnrollTablet');
      await console.tap(tester, 'help_back_to_assistance');

      expect(helpView(), findsNothing);
      expect(byKey('active_assistance_section'), findsOneWidget);
      expect(console.peers.sessions.single.isClosed, isFalse);
      expect(console.renderers.last.isDisplaying, isTrue);
      expect(console.remoteSessions.closedIds, isEmpty);
      expect(requestCounts(), before);
      await console.tap(tester, 'remote_home_button');
      expect(tester.takeException(), isNull);
    });

    testWidgets('H. back to a device detail, and the help keeps its guide', (
      tester,
    ) async {
      signInAsTechnician();
      await console.pump(tester);
      await console.tap(tester, 'device_open_detail_$deviceB');
      expect(byKey('device_detail_back'), findsOneWidget);

      await openHelp(tester);
      await console.tap(tester, 'help_guide_menu_troubleshooting');
      await console.tap(tester, 'help_back');
      expect(byKey('device_detail_back'), findsOneWidget);
      expect(find.text('Bodega Norte'), findsWidgets);

      await openHelp(tester);
      expect(guideTitle(tester), 'Solución de problemas');
    });

    testWidgets('H. opened from the history, it goes back there', (
      tester,
    ) async {
      await console.pump(tester);
      await console.tap(tester, 'console_nav_history');
      await openHelp(tester);
      expect(backLabel(tester), 'VOLVER AL HISTORIAL');

      await console.tap(tester, 'help_back');
      expect(byKey('history_scroll_view'), findsOneWidget);
    });

    testWidgets('the role is lost with the help open: back goes to the panel', (
      tester,
    ) async {
      await console.open(tester);
      console.users
        ..holdLists = true
        ..listFailure = const ForbiddenFailure();
      await console.tap(tester, 'administration_area_users');
      await openHelp(tester);
      expect(backLabel(tester), 'VOLVER A ADMINISTRACIÓN');

      console.auth.checkStatusResponse = sessionWith(const [UserRole.tecnico]);
      console.users.heldLists.last.complete();
      await console.settle(tester);

      expect(helpView(), findsOneWidget);
      expect(byKey('console_nav_administration'), findsNothing);
      expect(byKey('help_permissions_technician'), findsOneWidget);
      expect(backLabel(tester), 'VOLVER AL PANEL');
      await console.tap(tester, 'help_back');
      expect(byKey('console_scroll_view'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('I: sizes', () {
    for (final (size, hasSideMenu) in [
      (const Size(360, 800), false),
      (const Size(768, 1024), false),
      (const Size(1920, 1080), true),
    ]) {
      for (final isAdministrator in [true, false]) {
        testWidgets('${size.width.toInt()} px, '
            '${isAdministrator ? 'administrator' : 'technician'}', (
          tester,
        ) async {
          if (!isAdministrator) signInAsTechnician();
          await console.pump(tester, size: size);
          expect(tester.takeException(), isNull);
          await openHelp(tester);
          expect(tester.takeException(), isNull);

          expect(
            inHelp(find.byType(hasSideMenu ? ListTile : ChoiceChip)),
            findsNWidgets(4),
          );
          // The guide is never wider than the window, nor than reads well.
          final guide = tester.getSize(byKey('help_guide_addScale'));
          expect(guide.width, lessThanOrEqualTo(size.width - 48));
          expect(guide.width, lessThanOrEqualTo(860));

          for (final id in [
            'reEnrollTablet',
            'removeScale',
            'troubleshooting',
            'addScale',
          ]) {
            await console.tap(tester, 'help_guide_menu_$id');
            await tester.fling(helpView(), const Offset(0, -20000), 5000);
            await console.settle(tester);
            expect(tester.takeException(), isNull, reason: id);
          }
          await console.tap(tester, 'help_back');
          expect(byKey('console_scroll_view'), findsOneWidget);
        });
      }
    }
  });

  group('J: keyboard', () {
    /// Whether the focus is on [finder], or on the control it is made of.
    ///
    /// A key on the icon of a segment names the segment: the button around it
    /// is what takes the focus.
    bool focusIsOn(Finder finder) {
      final focused = FocusManager.instance.primaryFocus;
      final context = focused?.context;
      if (focused == null || focused is FocusScopeNode || context == null) {
        return false;
      }
      final target = finder.evaluate().single;
      final control = find
          .ancestor(
            of: finder,
            matching: find.byWidgetPredicate(
              (widget) => widget is ButtonStyleButton,
            ),
          )
          .evaluate();
      final owners = {target, if (control.isNotEmpty) control.first};
      if (owners.contains(context)) return true;
      var found = false;
      (context as Element).visitAncestorElements((element) {
        found = owners.contains(element);
        return !found;
      });
      return found;
    }

    Future<void> tabTo(WidgetTester tester, Finder finder) async {
      for (var i = 0; i < 40 && !focusIsOn(finder); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focusIsOn(finder), isTrue, reason: '$finder never got the focus');
    }

    testWidgets('J. AYUDA, the guides and the way back, with Tab and Enter', (
      tester,
    ) async {
      signInAsTechnician();
      await console.pump(tester);

      await tabTo(tester, byKey('console_nav_help'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await console.settle(tester);
      expect(helpView(), findsOneWidget);

      await tabTo(tester, byKey('help_guide_menu_reEnrollTablet'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await console.settle(tester);
      expect(guideTitle(tester), 'Re-enrolar una tablet');

      await tabTo(tester, byKey('help_guide_menu_troubleshooting'));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await console.settle(tester);
      expect(guideTitle(tester), 'Solución de problemas');

      await tabTo(tester, byKey('help_back'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await console.settle(tester);
      expect(helpView(), findsNothing);
      expect(byKey('console_scroll_view'), findsOneWidget);
    });

    testWidgets('J. the chips of a narrow window take the keyboard too', (
      tester,
    ) async {
      await console.pump(tester, size: const Size(768, 1024));
      await openHelp(tester);

      await tabTo(tester, byKey('help_guide_menu_troubleshooting'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await console.settle(tester);
      expect(guideTitle(tester), 'Solución de problemas');
    });

    testWidgets('J. titles and steps are headings for a screen reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await console.pump(tester);
      await openHelp(tester);

      // What is far below the window is not in the tree until scrolled to.
      Set<String> headingsOnScreen() => {
        for (final node in tester.semantics.simulatedAccessibilityTraversal())
          if (node.getSemanticsData().flagsCollection.isHeader)
            node.getSemanticsData().label,
      };
      final headings = headingsOnScreen();
      await tester.fling(helpView(), const Offset(0, -20000), 5000);
      await console.settle(tester);
      headings.addAll(headingsOnScreen());
      expect(
        headings,
        containsAll([
          'AYUDA',
          'GUÍAS',
          'Agregar una balanza nueva',
          'Paso 1. Preparar la tablet',
          'Paso 7. Finalizar la prueba',
        ]),
      );
      expect(
        find.bySemanticsLabel(RegExp(r'^Importante: Revisa el nombre')),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });

  group('K, L: session and network', () {
    testWidgets('K. SALIR from the help signs out, and the next console starts '
        'on the panel', (tester) async {
      await console.pump(tester);
      await openHelp(tester);

      await console.tap(tester, 'logout_button');
      expect(find.byType(LoginPage), findsOneWidget);
      expect(
        find.byKey(const Key('help_scroll_view'), skipOffstage: false),
        findsNothing,
      );
      expect(console.storage.token, isNull);

      console.auth.loginResponse = technicianSession;
      await tester.enterText(byKey('login_email_field'), 'tecnico@example.com');
      await tester.enterText(byKey('login_password_field'), 'Abc123');
      await console.tap(tester, 'login_submit_button');
      console.realtime.emitConnected();
      await console.settle(tester);

      expect(byKey('console_scroll_view'), findsOneWidget);
      expect(
        find.byKey(const Key('help_scroll_view'), skipOffstage: false),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('L. reading the manual asks nothing of anybody', (
      tester,
    ) async {
      await console.pump(tester);
      final before = requestCounts();

      await openHelp(tester);
      for (final id in [
        'reEnrollTablet',
        'removeScale',
        'troubleshooting',
        'addScale',
      ]) {
        await console.tap(tester, 'help_guide_menu_$id');
        await tester.fling(helpView(), const Offset(0, -20000), 5000);
        await console.settle(tester);
      }
      await console.tap(tester, 'help_back');
      await console.tap(tester, 'device_board_help');
      await console.tap(tester, 'console_nav_panel');
      await openHelp(tester);

      expect(requestCounts(), before);
    });

    testWidgets('L. ACTUALIZAR has nothing to read in the help', (
      tester,
    ) async {
      await console.pump(tester);
      expect(isButtonEnabled(tester, 'console_refresh_button'), isTrue);

      await openHelp(tester);
      expect(isButtonEnabled(tester, 'console_refresh_button'), isFalse);

      await console.tap(tester, 'help_back');
      expect(isButtonEnabled(tester, 'console_refresh_button'), isTrue);
    });
  });
}
