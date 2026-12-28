import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/failure.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/device_applications/domain/entities/device_application_inventory.dart';
import 'package:remote_control_web/features/device_applications/domain/usecases/load_device_applications.dart';
import 'package:remote_control_web/features/device_applications/presentation/bloc/device_applications/device_applications_cubit.dart';
import 'package:remote_control_web/features/device_applications/presentation/format/device_applications_labels.dart';
import 'package:remote_control_web/features/device_applications/presentation/widgets/device_applications_dialog.dart';
import 'package:remote_control_web/features/support/domain/entities/support_request_status.dart';

import '../../support/administration_console_harness.dart';
import '../../support/console_test_doubles.dart';
import '../../support/device_applications_test_doubles.dart';
import '../../support/history_test_doubles.dart';

const DeviceApplication notDetected = DeviceApplication(
  name: 'Jaguar',
  state: DeviceApplicationState.notDetected,
);
const DeviceApplication unknown = DeviceApplication(
  name: 'H1',
  state: DeviceApplicationState.unknown,
);

/// The application inventory, in the three places of the console that show it.
void main() {
  late AdministrationConsole console;

  setUp(() {
    console = AdministrationConsole()
      ..auth.checkStatusResponse = sessionWith(const [UserRole.tecnico])
      ..applications.inventory = buildInventory();
  });
  tearDown(() => console.dispose());

  Finder section() => byKey('device_applications_section');
  Finder inside(Finder parent, Finder child) =>
      find.descendant(of: parent, matching: child);
  Finder saying(Finder parent, String text) =>
      inside(parent, find.textContaining(text));

  Future<void> openDetail(
    WidgetTester tester, {
    String id = deviceId,
    Size size = const Size(1600, 1300),
  }) async {
    await console.pump(tester, size: size);
    await console.tap(tester, 'device_open_detail_$id');
  }

  Future<void> tapIn(WidgetTester tester, Finder parent, String key) async {
    final target = inside(parent, byKey(key));
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await console.settle(tester);
  }

  Future<void> refreshSection(WidgetTester tester) =>
      tapIn(tester, section(), 'device_applications_refresh');

  group('in the device detail', () {
    for (final role in [UserRole.tecnico, UserRole.admin]) {
      testWidgets('a ${role.wireValue} sees each state in its own group, the '
          'installed first', (tester) async {
        console.auth.checkStatusResponse = sessionWith([role]);
        await openDetail(tester);

        expect(console.applications.requestedIds, [deviceId]);
        expect(
          saying(section(), 'Última comprobación recibida: 23/12/2026 12:04'),
          findsOneWidget,
        );
        expect(saying(section(), kSnapshotNote), findsOneWidget);

        final installed = byKey('device_applications_installed');
        final missing = byKey('device_applications_not_detected');
        final noInformation = byKey('device_applications_unknown');
        expect(saying(installed, 'Instaladas (2)'), findsOneWidget);
        expect(saying(installed, 'Jaguar BT'), findsOneWidget);
        expect(saying(installed, 'Versión 3.4.1'), findsOneWidget);
        expect(saying(installed, 'Versión desconocida'), findsOneWidget);
        expect(inside(missing, find.text('Jaguar')), findsOneWidget);
        expect(saying(missing, kNotDetectedNote), findsOneWidget);
        expect(inside(noInformation, find.text('H1')), findsOneWidget);
        expect(saying(noInformation, kUnknownNote), findsOneWidget);
        // Neither group has anything of the other.
        expect(inside(missing, find.text('H1')), findsNothing);
        expect(inside(noInformation, find.text('Jaguar')), findsNothing);

        double top(Finder finder) => tester.getTopLeft(finder).dy;
        expect(top(installed), lessThan(top(missing)));
        expect(top(missing), lessThan(top(noInformation)));
      });
    }

    testWidgets(
      'a tablet that never reported is not one without applications',
      (tester) async {
        console.applications.inventory =
            const DeviceApplicationInventory.neverReported();
        await openDetail(tester);

        expect(saying(section(), kNeverReportedMessage), findsOneWidget);
        expect(saying(section(), 'Instaladas'), findsNothing);
        expect(saying(section(), 'No se detect'), findsNothing);
        expect(saying(section(), 'Última comprobación'), findsNothing);
      },
    );

    testWidgets('none installed: said of what was checked, no more', (
      tester,
    ) async {
      console.applications.inventory = buildInventory(
        applications: const [notDetected],
      );
      await openDetail(tester);
      expect(
        saying(section(), 'No se detectaron aplicaciones instaladas'),
        findsOneWidget,
      );
      expect(byKey('device_applications_unknown'), findsNothing);

      console.applications.inventory = buildInventory(
        applications: const [notDetected, unknown],
      );
      await refreshSection(tester);
      expect(
        saying(section(), 'ninguna de las aplicaciones que esta tablet'),
        findsOneWidget,
      );

      console.applications.inventory = buildInventory(
        applications: const [unknown],
      );
      await refreshSection(tester);
      expect(saying(section(), kNothingCheckedMessage), findsOneWidget);
      expect(saying(section(), 'No se detect'), findsNothing);
      expect(byKey('device_applications_not_detected'), findsNothing);
    });

    testWidgets('Offline: the data are of the last check', (tester) async {
      await openDetail(tester, id: deviceB);
      expect(console.applications.requestedIds, [deviceB]);
      expect(saying(section(), kOfflineSnapshotNote), findsOneWidget);
      expect(saying(section(), '23/12/2026 12:04'), findsOneWidget);
      expect(saying(section(), kSnapshotNote), findsNothing);

      console.applications.inventory =
          const DeviceApplicationInventory.neverReported();
      await refreshSection(tester);
      expect(saying(section(), kOfflineNeverReportedNote), findsOneWidget);
    });

    testWidgets('loading, then a failure that can be retried', (tester) async {
      final gate = Completer<void>();
      console.applications
        ..gate = gate.future
        ..failure = const NetworkFailure();
      await openDetail(tester);
      expect(byKey('device_applications_loading'), findsOneWidget);

      gate.complete();
      await console.settle(tester);
      expect(byKey('device_applications_error'), findsOneWidget);
      expect(saying(section(), 'Instaladas'), findsNothing);

      console.applications.failure = null;
      final retry = inside(section(), find.text('REINTENTAR'));
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await console.settle(tester);
      expect(byKey('device_applications_error'), findsNothing);
      expect(byKey('device_applications_installed'), findsOneWidget);
    });

    testWidgets('a failed refresh keeps the data, with their date', (
      tester,
    ) async {
      await openDetail(tester);
      console.applications.failure = const TimeoutFailure();
      await refreshSection(tester);

      final notice = byKey('device_applications_refresh_failure');
      expect(saying(notice, 'No se pudo actualizar.'), findsOneWidget);
      expect(saying(notice, 'comprobación del 23/12/2026 12:04'), findsOne);
      expect(saying(section(), 'Versión 3.4.1'), findsOneWidget);
      expect(
        saying(section(), 'Última comprobación recibida: 23/12/2026 12:04'),
        findsOneWidget,
      );

      console.applications.failure = null;
      await refreshSection(tester);
      expect(notice, findsNothing);
    });

    testWidgets('read once: not on presence, a resize or coming back to it', (
      tester,
    ) async {
      await openDetail(tester);

      console.realtime.emitDevicePresenceUpdated(deviceId);
      await console.settle(tester);
      tester.view.physicalSize = const Size(700, 1300);
      await console.settle(tester);
      await console.tap(tester, 'console_nav_history');
      await console.tap(tester, 'console_nav_panel');
      expect(section(), findsOneWidget);
      expect(console.applications.requestedIds, hasLength(1));

      await refreshSection(tester);
      expect(console.applications.requestedIds, hasLength(2));
    });

    testWidgets('a 401 ends the session', (tester) async {
      console.applications.failure = const AuthFailure();
      await openDetail(tester);
      expect(find.byType(LoginPage), findsOneWidget);
    });

    testWidgets('a 403 asks who the user is and stays in its block', (
      tester,
    ) async {
      final checks = console.auth.checkStatusTokens.length;
      console.applications.failure = const ForbiddenFailure();
      await openDetail(tester);
      expect(byKey('device_applications_error'), findsOneWidget);
      expect(byKey('device_detail_status'), findsOneWidget);
      expect(console.auth.checkStatusTokens.length, greaterThan(checks + 1));
    });
  });

  group('from a request', () {
    const button = 'request_applications_$requestId';
    final dialog = byKey('device_applications_dialog');

    testWidgets('whatever its state while it is open, without touching it', (
      tester,
    ) async {
      for (final status in [
        SupportRequestStatus.waiting,
        SupportRequestStatus.assigned,
        SupportRequestStatus.accepted,
      ]) {
        console.supportRequests.requests = [
          buildSupportRequest(
            status: status,
            technician: status == SupportRequestStatus.waiting
                ? null
                : technicianId,
          ),
        ];
        await tester.pumpWidget(const SizedBox());
        await console.pump(tester);
        await console.tap(tester, button);

        expect(saying(dialog, 'Tablet Prueba · 132-491-092'), findsOneWidget);
        expect(saying(dialog, 'Versión 3.4.1'), findsOneWidget);
        await tapIn(tester, dialog, 'device_applications_close');
        expect(dialog, findsNothing);
      }
      expect(console.supportRequests.assignedIds, isEmpty);
      expect(console.applications.requestedIds, List.filled(3, deviceId));
    });

    testWidgets('nothing is read until it is opened; it follows presence', (
      tester,
    ) async {
      console.supportRequests.requests = [buildSupportRequest()];
      await console.pump(tester);
      expect(console.applications.requestedIds, isEmpty);

      await console.tap(tester, button);
      expect(saying(dialog, kOfflineSnapshotNote), findsNothing);
      console.devices.devices = [buildDevice(isOnline: false)];
      console.realtime.emitDevicePresenceUpdated(deviceId);
      await console.settle(tester);
      expect(saying(dialog, kOfflineSnapshotNote), findsOneWidget);
      expect(console.applications.requestedIds, hasLength(1));
    });

    testWidgets('a 401 takes the dialog away with the session', (tester) async {
      console.supportRequests.requests = [buildSupportRequest()];
      await console.pump(tester);
      await console.tap(tester, button);
      console.applications.failure = const AuthFailure();
      await tapIn(tester, dialog, 'device_applications_refresh');
      expect(dialog, findsNothing);
      expect(find.byType(LoginPage), findsOneWidget);
    });
  });

  group('during an assistance', () {
    final panel = byKey('device_applications_panel');

    testWidgets('opening, refreshing and failing leave it as it was', (
      tester,
    ) async {
      console.holdAssistance();
      await console.pump(tester);
      await console.connectAssistance(tester);
      final renderer = console.renderers.last;
      final tracks = renderer.attachedTracks.length;
      final peers = console.peers.sessions.length;
      expect(console.applications.requestedIds, isEmpty);

      await console.tap(tester, 'device_applications_toggle');
      expect(saying(panel, 'Versión 3.4.1'), findsOneWidget);
      for (final failure in const [
        NetworkFailure(),
        ServerFailure(),
        ForbiddenFailure(),
        NotFoundFailure(),
        null,
      ]) {
        console.applications.failure = failure;
        await tapIn(tester, panel, 'device_applications_refresh');
        expect(saying(panel, 'Versión 3.4.1'), findsOneWidget);
      }

      // Folded and opened again, it is not read again.
      await console.tap(tester, 'device_applications_toggle');
      expect(panel, findsNothing);
      await console.tap(tester, 'device_applications_toggle');
      expect(console.applications.requestedIds, List.filled(6, deviceId));

      expect(byKey('active_assistance_section'), findsOneWidget);
      expect(console.remoteSessions.closedIds, isEmpty);
      expect(console.renderers.last, same(renderer));
      expect(renderer.isDisposed, isFalse);
      expect(renderer.attachedTracks, hasLength(tracks));
      expect(console.peers.sessions, hasLength(peers));
    });

    testWidgets('neither does the detail nor the dialog of another request', (
      tester,
    ) async {
      console
        ..supportRequests.requests = [
          buildSupportRequest(onDevice: deviceB, isDeviceOnline: true),
        ]
        ..holdAssistance();
      await console.pump(tester);
      await console.connectAssistance(tester);
      final renderer = console.renderers.last;

      await console.tap(tester, 'request_applications_$requestId');
      final dialog = byKey('device_applications_dialog');
      expect(dialog, findsOneWidget);
      await tapIn(tester, dialog, 'device_applications_refresh');
      await tapIn(tester, dialog, 'device_applications_close');
      await console.tap(tester, 'device_open_detail_$deviceId');
      await refreshSection(tester);
      await console.tap(tester, 'device_detail_back');

      expect(byKey('active_assistance_section'), findsOneWidget);
      expect(console.remoteSessions.closedIds, isEmpty);
      expect(console.renderers.last, same(renderer));
      expect(renderer.isDisposed, isFalse);
    });
  });

  group('accessibility', () {
    testWidgets('long texts and large type fit in a dialog 360 px wide', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      console.applications.inventory = buildInventory(
        applications: [
          DeviceApplication(
            name: 'Aplicación con un nombre comercial muy largo ' * 2,
            state: DeviceApplicationState.installed,
            versionName: '1.0.25-beta+${'9' * 50}',
          ),
          notDetected,
          unknown,
        ],
      );
      final cubit = DeviceApplicationsCubit(
        deviceId: deviceId,
        loadDeviceApplications: LoadDeviceApplications(
          repository: console.applications,
        ),
      );
      addTearDown(cubit.close);
      await cubit.loadOnce();
      console.applications.failure = const NetworkFailure();
      await cubit.refresh();

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              textScaler: TextScaler.linear(1.5),
            ),
            child: BlocProvider.value(
              value: cubit,
              child: const DeviceApplicationsDialog(
                deviceLabel: 'Tablet con un nombre bastante largo',
                publicId: '132-491-092',
                calendar: FixedOffsetLocalCalendar(Duration(hours: -3)),
                isOnline: false,
              ),
            ),
          ),
        ),
      );

      expect(byKey('device_applications_unknown'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the detail and the assistance at 360 px', (tester) async {
      console.holdAssistance();
      await console.pump(tester, size: const Size(360, 800));
      await console.connectAssistance(tester);
      await console.tap(tester, 'device_applications_toggle');
      await console.tap(tester, 'device_open_detail_$deviceId');
      expect(section(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('headings, one stop per application, and named controls', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await openDetail(tester);

      for (final title in [
        'Instaladas (2)',
        'No detectadas (1)',
        'Sin información (1)',
      ]) {
        expect(
          tester.getSemantics(find.text(title)),
          isSemantics(label: title, isHeader: true),
        );
      }
      expect(
        tester.getSemantics(find.text('Jaguar BT')).label,
        'Jaguar BT\nVersión 3.4.1',
      );
      expect(find.bySemanticsLabel('Actualizar aplicaciones'), findsOneWidget);

      console.applications.failure = const NetworkFailure();
      await refreshSection(tester);
      expect(
        tester
            .getSemantics(byKey('device_applications_refresh_failure'))
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
      semantics.dispose();
    });

    testWidgets('the button of a request says whose applications they are', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      console.supportRequests.requests = [buildSupportRequest()];
      await console.pump(tester);
      expect(
        find.bySemanticsLabel('Ver aplicaciones de Tablet Prueba'),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });
}
