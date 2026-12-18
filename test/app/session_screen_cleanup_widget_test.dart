import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/core/error/result.dart';
import 'package:remote_control_web/features/auth/domain/entities/user_role.dart';
import 'package:remote_control_web/features/auth/presentation/bloc/user_session/user_session_bloc.dart';
import 'package:remote_control_web/features/auth/presentation/pages/login_page.dart';
import 'package:remote_control_web/features/auth/presentation/widgets/session_dialog.dart';
import 'package:remote_control_web/features/remote_session_history/domain/entities/remote_session_history_page.dart';

import '../support/administration_console_harness.dart';
import '../support/auth_test_doubles.dart';
import '../support/history_test_doubles.dart';

/// WEB Prompt 40: when the session ends, nothing that was open may stay over the
/// login page, whoever opened it.
void main() {
  late AdministrationConsole console;

  setUp(() {
    console = AdministrationConsole();
    console.history.responder = (request) => Success(
      RemoteSessionHistoryPage(
        items: [buildHistoryEntry()],
        page: 1,
        limit: 20,
        total: 1,
        totalPages: 1,
      ),
    );
  });
  tearDown(() => console.dispose());

  /// Only the page of the application is left on the navigator.
  void expectOnlyLogin(WidgetTester tester) {
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.byType(ModalBarrier, skipOffstage: false), findsOneWidget);
    expect(
      tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  }

  Future<void> openHistory(WidgetTester tester) async {
    await console.pump(tester);
    await console.tap(tester, 'console_nav_history');
  }

  Future<void> openHistoryDetail(WidgetTester tester) async {
    await openHistory(tester);
    await console.tap(tester, 'history_row_${buildHistoryEntry().id}');
    expect(byKey('history_detail_dialog'), findsOneWidget);
  }

  /// How a session can end, from the outside.
  final endings = <String, Future<void> Function(WidgetTester tester)>{
    'a 401': (tester) => console.rejectSession(tester),
    'another tab signing out': (tester) async {
      console.storage.signOutFromAnotherTab();
      await console.settle(tester);
    },
    'another tab signing in as somebody else': (tester) async {
      console.storage.signInFromAnotherTab(technicianOfAnotherTab);
      await console.settle(tester);
    },
    'a revoked account': (tester) async {
      console.auth.checkStatusError = unauthorized;
      console.realtime.emitServerDisconnected();
      await console.settle(tester);
    },
  };

  endings.forEach((label, end) {
    testWidgets('the history detail goes with the session: $label', (
      tester,
    ) async {
      await openHistoryDetail(tester);

      await end(tester);

      expectOnlyLogin(tester);
      expect(byKey('history_detail_dialog'), findsNothing);
      expect(find.textContaining('Tablet Tolva 01'), findsNothing);
    });
  });

  testWidgets('not one frame of it is painted over the login page', (
    tester,
  ) async {
    await openHistoryDetail(tester);

    console.storage.signInFromAnotherTab(technicianOfAnotherTab);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      if (find.byType(LoginPage).evaluate().isNotEmpty) {
        expect(byKey('history_detail_dialog'), findsNothing);
      }
    }
    expectOnlyLogin(tester);
  });

  testWidgets('a click outside still closes the history detail', (
    tester,
  ) async {
    await openHistoryDetail(tester);
    await tester.tapAt(const Offset(5, 5));
    await console.settle(tester);
    expect(byKey('history_detail_dialog'), findsNothing);
    expect(find.byType(LoginPage), findsNothing);
  });

  testWidgets('a date picker goes too', (tester) async {
    await openHistory(tester);
    await tester.tap(find.text('Desde'));
    await console.settle(tester);
    expect(find.byType(DatePickerDialog), findsOneWidget);

    await console.rejectSession(tester);
    expectOnlyLogin(tester);
    expect(find.byType(DatePickerDialog), findsNothing);
  });

  testWidgets('an open dropdown goes too', (tester) async {
    await openHistory(tester);
    await console.tap(tester, 'history_page_size');
    expect(
      tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
      isTrue,
    );

    await console.rejectSession(tester);
    expectOnlyLogin(tester);
  });

  testWidgets('a dialog that was fading out shows nothing any more', (
    tester,
  ) async {
    await openHistoryDetail(tester);
    await tester.tap(byKey('history_detail_close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(byKey('history_detail_dialog'), findsOneWidget);

    console.storage.signOutFromAnotherTab();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));

    expect(byKey('history_detail_dialog'), findsNothing);
    await console.settle(tester);
    expectOnlyLogin(tester);
  });

  testWidgets('a notice about somebody does not reach the login page', (
    tester,
  ) async {
    await console.open(tester);
    await console.choose(tester, 'setEnabled');
    await console.tap(tester, 'device_access_confirm');
    expect(find.textContaining('quedó deshabilitado'), findsOneWidget);

    await console.rejectSession(tester);

    expectOnlyLogin(tester);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.textContaining('quedó deshabilitado'), findsNothing);
  });

  testWidgets('a dialog asked for once it is over never opens', (tester) async {
    await console.pump(tester);
    final context = tester.element(byKey('console_scroll_view'));
    console.storage.signOutFromAnotherTab();
    // The session is over, and its console still on screen until the next frame.
    await tester.idle();

    final answer = showSessionDialog<String>(
      context,
      builder: (_) => const Dialog(key: Key('late_dialog')),
    );
    await console.settle(tester);

    expect(await answer, isNull);
    expect(byKey('late_dialog'), findsNothing);
    expectOnlyLogin(tester);
  });

  testWidgets('the login page says what happened, and signing in again starts '
      'from nothing', (tester) async {
    await openHistoryDetail(tester);
    console.storage.signInFromAnotherTab(technicianOfAnotherTab);
    await console.settle(tester);
    expect(find.textContaining(kReplacedInAnotherTabNotice), findsOneWidget);

    console.auth.loginResponse = sessionWith(const [UserRole.admin]);
    await tester.enterText(byKey('login_email_field'), 'admin@google.com');
    await tester.enterText(byKey('login_password_field'), 'Abc12345');
    await console.tap(tester, 'login_submit_button');

    expect(find.byType(LoginPage), findsNothing);
    expect(byKey('history_detail_dialog'), findsNothing);
    expect(find.text('HISTORIAL'), findsOneWidget);
    expect(
      console.storage.stored!.userId,
      isNot(technicianOfAnotherTab.user.id),
    );
  });
}

final technicianOfAnotherTab = buildSession(
  user: buildUser(
    id: '22222222-2222-4222-8222-222222222222',
    email: 'otro@example.com',
    fullName: 'Otra Persona',
    roles: const [UserRole.tecnico],
  ),
  token: 'another-tab-jwt',
);
