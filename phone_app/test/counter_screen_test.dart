import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:punch_tracker/main.dart';

void main() {
  testWidgets(
    'manual count, chart navigation and undo work from persisted history',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const channel = MethodChannel('punch_tracker/wear');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final records = <Map<String, dynamic>>[];
      final time = DateTime.now().millisecondsSinceEpoch;

      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'nodes' || 'recordings':
            return [];
          case 'history':
            return records;
          case 'addManual':
            final entry = {
              'payload': jsonEncode({
                'v': 1,
                'manual': true,
                'id': 'manual-1',
                'occurredAtMs': time,
              }),
              'savedAtMs': time,
            };
            records.add(entry);
            return entry;
          case 'undoManual':
            records.clear();
            return true;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(const PunchTracker());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add punch'));
      await tester.tap(find.text('Add punch'));
      await tester.pumpAndSettle();
      expect(records, hasLength(1));
      expect(find.text('1'), findsWidgets);
      await tester.tap(find.text('Progress'));
      await tester.pumpAndSettle();
      expect(find.text('Punch volume'), findsOneWidget);
      await tester.ensureVisible(find.text('Punch mix'));
      expect(find.text('Manual'), findsOneWidget);
      await tester.ensureVisible(find.text('28 days'));
      await tester.tap(find.text('28 days'));
      await tester.pumpAndSettle();
      expect(find.text('Your last 28 days of training.'), findsOneWidget);
      final jab = find.widgetWithText(ActionChip, 'Jab');
      await tester.ensureVisible(jab);
      await tester.pumpAndSettle();
      await tester.tap(jab);
      await tester.pumpAndSettle();
      expect(find.text('Menzel & Potthast, 2021'), findsOneWidget);
      expect(find.text('Liu et al., 2022'), findsOneWidget);
      final chart = find.byWidgetPredicate(
        (widget) =>
            widget is BarChart &&
            widget.data.extraLinesData.horizontalLines.isNotEmpty,
      );
      expect(
        tester
            .widget<BarChart>(chart)
            .data
            .extraLinesData
            .horizontalLines
            .map((line) => line.y),
        [6.9, 7.9],
      );
      final showSecond = find.widgetWithText(ChoiceChip, 'Show');
      await tester.ensureVisible(showSecond);
      await tester.pumpAndSettle();
      await tester.tap(showSecond);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<BarChart>(chart)
            .data
            .extraLinesData
            .horizontalLines
            .map((line) => line.y),
        [6.317, 7.162],
      );

      await tester.tap(find.text('Counter'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Undo last manual punch'));
      await tester.tap(find.byTooltip('Undo last manual punch'));
      await tester.pumpAndSettle();
      expect(records, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
