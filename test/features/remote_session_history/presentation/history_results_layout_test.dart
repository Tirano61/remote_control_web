import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_web/features/remote_session_history/presentation/widgets/history_results.dart';

import '../../../support/history_test_doubles.dart';

/// WEB Prompt 34: in Chrome, with the window at about 775 px, the history of
/// the device detail was a table whose last column cut its button to
/// "VER DETALL". The table must never cut that label, at any width where it is
/// a table; the cards below the breakpoint are unchanged.
void main() {
  Future<List<String>> pumpResults(
    WidgetTester tester, {
    required double width,
    required bool showDevice,
  }) async {
    tester.view.physicalSize = Size(width + 40, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: HistoryResults(
                  entries: [buildHistoryEntry()],
                  calendar: const FixedOffsetLocalCalendar(Duration(hours: -3)),
                  showTechnician: true,
                  showDevice: showDevice,
                  onViewDetail: (entry) => opened.add(entry.id),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return opened;
  }

  /// Whether the paragraph was laid out narrower than its text needs: with
  /// `softWrap: false` that text is cut, not wrapped.
  bool isCut(WidgetTester tester, Finder text) {
    final paragraph = tester.renderObject<RenderParagraph>(text);
    return paragraph.size.width + 0.5 <
        paragraph.getMaxIntrinsicWidth(double.infinity);
  }

  // Device detail: a table from 640 px. Console history: a table from 900 px.
  for (final (width, showDevice) in const [
    (640.0, false),
    (680.0, false),
    (720.0, false),
    (760.0, false),
    (900.0, true),
    (960.0, true),
    (1400.0, false),
    (1600.0, true),
  ]) {
    testWidgets(
      'table at ${width.toInt()} px (${showDevice ? 'console' : 'device '
                'detail'}): VER DETALLE whole and on one line',
      (tester) async {
        final opened = await pumpResults(
          tester,
          width: width,
          showDevice: showDevice,
        );

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('history_table')), findsOneWidget);
        final label = find.text('VER DETALLE');
        expect(label, findsOneWidget);
        expect(isCut(tester, label), isFalse);

        // The row's own cell still holds it.
        final row = tester.getRect(
          find.byKey(Key('history_row_${buildHistoryEntry().id}')),
        );
        final rect = tester.getRect(label);
        expect(rect.right, lessThanOrEqualTo(row.right));

        // Same button, same detail.
        await tester.tap(
          find.byKey(Key('history_detail_button_${buildHistoryEntry().id}')),
        );
        expect(opened, [buildHistoryEntry().id]);
      },
    );
  }

  testWidgets('below the breakpoint the cards are unchanged', (tester) async {
    await pumpResults(tester, width: 420, showDevice: false);

    expect(find.byKey(const Key('history_cards')), findsOneWidget);
    expect(find.text('VER DETALLE'), findsOneWidget);
    expect(isCut(tester, find.text('VER DETALLE')), isFalse);
  });
}
