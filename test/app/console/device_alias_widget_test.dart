import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/device_administration/domain/entities/device_field.dart';
import 'package:remote_control_web/features/remote_session/domain/entities/remote_session_status.dart';

import '../../support/administration_console_harness.dart';
import '../../support/console_test_doubles.dart';
import '../../support/history_test_doubles.dart';
import '../../support/remote_session_test_doubles.dart';

const String alias = 'Balanza del galpón';
const String longAlias =
    'Balanza de la planta de acopio junto al galpón de fertilizan';

/// The alias of a device: where it is seen, who changes it, and what happens
/// when it changes while somebody is using the console.
void main() {
  late AdministrationConsole console;

  setUp(() => console = AdministrationConsole());
  tearDown(() => console.dispose());

  final savedAt = DateTime.utc(2026, 12, 18, 9);

  /// The first device as the backend has it now.
  void store(
    String? value, {
    String name = 'Tablet Tolva',
    DateTime? updatedAt,
  }) => console.devices.devices = [
    buildDevice(
      name: name,
      alias: value,
      publicId: '132-491-092',
      updatedAt: updatedAt ?? savedAt,
    ),
    console.devices.devices.last,
  ];

  /// The tablet, or another console, changed it.
  Future<void> change(WidgetTester tester, String? value) async {
    store(value, updatedAt: savedAt.add(const Duration(hours: 1)));
    console.realtime.emitDeviceUpdated(deviceId);
    await console.settle(tester);
  }

  void asTechnician() =>
      console.auth.checkStatusResponse = sessionWith(const [UserRole.tecnico]);

  String typed(WidgetTester tester, [DeviceField field = DeviceField.alias]) =>
      tester
          .widget<TextField>(
            find.descendant(
              of: byKey('device_form_${field.name}'),
              matching: find.byType(TextField),
              matchRoot: true,
            ),
          )
          .controller!
          .text;

  Finder banner(String text) => find.descendant(
    of: byKey('device_form_error'),
    matching: find.textContaining(text),
  );

  group('for a technician', () {
    testWidgets('board and detail show it next to name and identifier', (
      tester,
    ) async {
      asTechnician();
      store(alias);
      await console.pump(tester);

      expect(find.text('Alias: $alias'), findsOneWidget);
      expect(find.text('Tablet Tolva'), findsWidgets);
      expect(find.textContaining('132-491-092'), findsWidgets);
      expect(byKey('console_nav_administration'), findsNothing);

      await console.tap(tester, 'device_open_detail_$deviceId');
      expect(byKey('device_detail_alias'), findsOneWidget);
      expect(find.textContaining('132-491-092'), findsWidgets);
      // Seen, not edited.
      expect(byKey('device_detail_administration'), findsNothing);
      expect(find.text('EDITAR DATOS'), findsNothing);
    });

    testWidgets('without one, nothing is made up', (tester) async {
      asTechnician();
      await console.pump(tester);
      expect(find.textContaining('Alias:'), findsNothing);

      await console.tap(tester, 'device_open_detail_$deviceId');
      expect(byKey('device_detail_alias'), findsNothing);
      expect(find.textContaining('Sin alias'), findsOneWidget);
    });

    testWidgets('a change is on screen without reloading', (tester) async {
      asTechnician();
      await console.pump(tester);
      await change(tester, alias);
      expect(find.text('Alias: $alias'), findsOneWidget);

      await change(tester, null);
      expect(find.textContaining('Alias:'), findsNothing);
    });

    testWidgets('a session rejected by that read goes to the login', (
      tester,
    ) async {
      asTechnician();
      await console.pump(tester);
      console.devices.failure = const AuthFailure();
      await change(tester, alias);
      expect(find.byType(LoginPage), findsOneWidget);
    });
  });

  group('for an administrator', () {
    Future<void> edit(WidgetTester tester) async {
      await console.open(tester);
      await console.choose(tester, 'edit');
    }

    testWidgets('it is added', (tester) async {
      await edit(tester);
      await console.type(tester, DeviceField.alias, '  $alias ');
      await console.tap(tester, 'device_form_submit');

      expect(console.administration.updated.single.changes, {
        DeviceField.alias: alias,
      });
      expect(inAdminRow(deviceId, alias), findsWidgets);
      expect(inAdminRow(deviceId, 'Tablet Tolva'), findsWidgets);
    });

    testWidgets('it is removed, and the form says so before', (tester) async {
      store(alias);
      await edit(tester);
      expect(typed(tester), alias);

      await console.type(tester, DeviceField.alias, '');
      expect(find.text('Al guardar se quitará el alias.'), findsOneWidget);
      await console.tap(tester, 'device_form_submit');

      expect(console.administration.updated.single.changes, {
        DeviceField.alias: '',
      });
      expect(inAdminRow(deviceId, 'Alias'), findsNothing);
    });

    testWidgets('it can be given when creating', (tester) async {
      await console.open(tester);
      await console.tap(tester, 'device_admin_create');
      await console.type(tester, DeviceField.alias, alias);
      await console.tap(tester, 'device_form_submit');
      expect(console.administration.created.single, {DeviceField.alias: alias});
    });

    testWidgets('what the backend refuses keeps what was typed', (
      tester,
    ) async {
      await edit(tester);
      console.administration.failure = const ValidationFailure('No es válido.');
      await console.type(tester, DeviceField.alias, alias);
      await console.tap(tester, 'device_form_submit');

      expect(typed(tester), alias);
      expect(banner('No es válido.'), findsOneWidget);
      expect(byKey('device_form_read_current'), findsNothing);
      expect(isButtonEnabled(tester, 'device_form_submit'), isTrue);
    });

    testWidgets('a lost answer, not applied: both values, and the warning', (
      tester,
    ) async {
      store('Vieja');
      await edit(tester);
      console.administration.failure = const NetworkFailure();
      await console.type(tester, DeviceField.alias, alias);
      await console.tap(tester, 'device_form_submit');

      expect(typed(tester), alias);
      expect(find.text('Valor actual en el servidor: Vieja'), findsOneWidget);
      expect(banner('todavía podría llegar con demora'), findsOneWidget);
      expect(console.administration.updated, hasLength(1));

      // It arrives after that read: asking again says so.
      store(alias, updatedAt: savedAt.add(const Duration(minutes: 1)));
      await console.tap(tester, 'device_form_read_current');
      expect(banner('ya tenía lo que enviaste'), findsOneWidget);
      expect(find.text('CERRAR'), findsOneWidget);
      expect(typed(tester), alias);
      expect(console.administration.updated, hasLength(1));
    });

    testWidgets('a lost answer that cannot be checked promises nothing', (
      tester,
    ) async {
      await edit(tester);
      console.administration.failure = const NetworkFailure();
      console.devices
        ..failure = const NetworkFailure()
        ..failureAfterFirstLoad = const NetworkFailure();
      await console.type(tester, DeviceField.alias, alias);
      await console.tap(tester, 'device_form_submit');

      expect(banner('Tampoco se pudo consultar'), findsOneWidget);
      expect(banner('todavía podría llegar con demora'), findsOneWidget);
      expect(typed(tester), alias);
      expect(console.administration.updated, hasLength(1));
    });

    testWidgets('a change of the tablet does not erase what is being typed', (
      tester,
    ) async {
      store('Vieja');
      await edit(tester);
      await console.type(tester, DeviceField.alias, 'Escribien');
      await change(tester, 'De la tablet');

      expect(typed(tester), 'Escribien');
      expect(
        find.text('Valor actual en el servidor: De la tablet'),
        findsOneWidget,
      );
    });

    testWidgets('a field nobody touched follows it, and is not sent', (
      tester,
    ) async {
      store('Vieja');
      await edit(tester);
      await console.type(tester, DeviceField.deviceName, 'Tolva Sur');
      await change(tester, 'De la tablet');

      expect(typed(tester), 'De la tablet');
      expect(typed(tester, DeviceField.deviceName), 'Tolva Sur');
      await console.tap(tester, 'device_form_submit');
      expect(console.administration.updated.single.changes, {
        DeviceField.deviceName: 'Tolva Sur',
      });
    });

    testWidgets('an older answer does not take the form back', (tester) async {
      store('Vieja');
      await edit(tester);
      await change(tester, 'Nueva');
      store('Vieja');
      console.realtime.emitDeviceUpdated(deviceId);
      await console.settle(tester);
      expect(typed(tester), 'Nueva');
    });

    testWidgets('found by its alias', (tester) async {
      store(alias);
      await console.open(tester);
      await tester.enterText(byKey('device_admin_search'), 'galpon');
      await console.settle(tester);
      expect(adminRow(deviceId), findsOneWidget);
      expect(adminRow(deviceB), findsNothing);
    });

    testWidgets('a problem of the field and of the save are announced', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await edit(tester);
      console.administration.failure = const NetworkFailure();
      await console.type(tester, DeviceField.alias, alias);
      await console.tap(tester, 'device_form_submit');
      expect(
        find.ancestor(
          of: byKey('device_form_error'),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.liveRegion == true,
          ),
        ),
        findsWidgets,
      );
      semantics.dispose();
    });
  });

  group('during an assistance', () {
    void hold(String? value) =>
        console.remoteSessions.current = buildRemoteSession(
          status: RemoteSessionStatus.active,
          connectedAt: DateTime.utc(2026, 12, 18, 12, 34),
          device: buildRemoteSessionDevice(name: 'Tablet Tolva', alias: value),
        );

    /// Nothing of the connection was touched, and the control still works.
    Future<void> expectSameAssistance(WidgetTester tester) async {
      expect(console.peers.sessions, hasLength(1));
      expect(console.peers.sessions.single.isClosed, isFalse);
      expect(console.renderers.created, hasLength(1));
      expect(console.renderers.last.isDisposed, isFalse);
      expect(console.renderers.last.isDisplaying, isTrue);
      expect(console.remoteSessions.closedIds, isEmpty);
      expect(console.realtime.connectCount, 1);
      await console.tap(tester, 'remote_home_button');
      expect(console.peers.last.sentRemoteControlCommands, hasLength(1));
    }

    setUp(() {
      console.holdAssistance();
      hold('Vieja');
    });

    testWidgets('the text changes and nothing else does', (tester) async {
      await console.pump(tester);
      await console.connectAssistance(tester);
      expect(byKey('remote_session_device_alias'), findsOneWidget);
      final video = tester.element(byKey('remote_screen_video'));

      hold(alias);
      await change(tester, alias);
      await change(tester, alias);

      expect(
        find.descendant(
          of: byKey('active_assistance_section'),
          matching: find.textContaining(alias),
        ),
        findsWidgets,
      );
      expect(tester.element(byKey('remote_screen_video')), same(video));
      await expectSameAssistance(tester);
    });

    testWidgets('a network cut in that read does not suspend control', (
      tester,
    ) async {
      await console.pump(tester);
      await console.connectAssistance(tester);
      console.remoteSessions.currentFailure = const NetworkFailure();

      await change(tester, alias);

      expect(byKey('remote_session_error_banner'), findsNothing);
      await expectSameAssistance(tester);
    });

    testWidgets('a text being written for the tablet is not lost', (
      tester,
    ) async {
      await console.pump(tester);
      await console.connectAssistance(tester);
      await console.tap(tester, 'remote_text_button');
      await tester.enterText(byKey('remote_text_field'), 'a medio escri');

      hold(alias);
      await change(tester, alias);

      expect(byKey('remote_text_dialog'), findsOneWidget);
      expect(find.text('a medio escri'), findsOneWidget);
    });

    testWidgets('an administrator renaming it keeps it as it was', (
      tester,
    ) async {
      store('Vieja');
      await console.pump(tester);
      await console.connectAssistance(tester);
      await console.tap(tester, 'console_nav_administration');
      await console.choose(tester, 'edit');
      await console.type(tester, DeviceField.alias, alias);
      hold(alias);
      console.remoteSessions.currentFailure = const NetworkFailure();
      await console.tap(tester, 'device_form_submit');
      await console.tap(tester, 'administration_back_to_assistance');

      await expectSameAssistance(tester);
    });
  });

  testWidgets('the history says it is the current one', (tester) async {
    console.history.responder = (request) =>
        Success(buildHistoryPage([buildHistoryEntry(deviceAlias: alias)]));
    await console.pump(tester);
    await console.tap(tester, 'console_nav_history');

    expect(find.textContaining(alias), findsWidgets);
    expect(find.textContaining('384-729-142'), findsWidgets);
    expect(byKey('history_current_names_note'), findsOneWidget);
  });

  for (final width in const [360.0, 420.0, 768.0]) {
    testWidgets('a long alias fits at $width', (tester) async {
      final size = Size(width, 900);
      store(longAlias, name: 'Tablet Tolva 01 de la planta principal');
      console.supportRequests.requests = [
        buildSupportRequest(device: buildSupportDevice(alias: longAlias)),
      ];
      console.history.responder = (request) => Success(
        buildHistoryPage([buildHistoryEntry(deviceAlias: longAlias)]),
      );
      await console.pump(tester, size: size);
      expect(tester.takeException(), isNull);
      await console.tap(tester, 'console_nav_history');
      expect(tester.takeException(), isNull);
      await console.tap(tester, 'console_nav_administration');
      expect(tester.takeException(), isNull);
      await console.choose(tester, 'edit');
      expect(typed(tester), longAlias);
      expect(tester.takeException(), isNull);
    });
  }
}
