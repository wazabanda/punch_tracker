import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:punch_core/punch_core.dart';
import 'package:punch_tracker/main.dart';

void main() {
  testWidgets('calibrates and counts a straight from native sample batches', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(396, 396);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const control = MethodChannel('punch_tracker/detection');
    const samples = MethodChannel('punch_tracker/samples');
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(control, (call) async {
      calls.add(call);
      if (call.method == 'load') return <String, dynamic>{};
      return null;
    });
    messenger.setMockMethodCallHandler(samples, (_) async => null);
    addTearDown(() {
      messenger.setMockMethodCallHandler(control, null);
      messenger.setMockMethodCallHandler(samples, null);
    });
    Future<void> feed(int start, int duration, double ax) async {
      final rows = [
        for (var t = start; t < start + duration; t += 10)
          Float64List.fromList([
            t.toDouble(),
            ax,
            0,
            standardGravity,
            0,
            0,
            0,
            16,
            0,
          ]),
      ];
      await messenger.handlePlatformMessage(
        samples.name,
        const StandardMethodCodec().encodeSuccessEnvelope(rows),
        (_) {},
      );
      await tester.pump();
    }

    await tester.pumpWidget(const PunchTracker());
    await tester.ensureVisible(find.text('Practice'));
    await tester.tap(find.text('Practice'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Calibrate'));
    await tester.tap(find.text('Calibrate'));
    await tester.pumpAndSettle();
    await feed(0, 3010, 0);
    expect(find.text('Throw one straight'), findsOneWidget);
    final promptsBeforePunch = calls
        .where((call) => call.method == 'calibrationState')
        .map(
          (call) => CalibrationUpdate.fromJson(
            jsonDecode(call.arguments['json'] as String)
                as Map<String, dynamic>,
          ),
        )
        .toList();
    expect(promptsBeforePunch.first.phase, CalibrationPhase.guard);
    expect(
      promptsBeforePunch.any(
        (update) =>
            update.phase == CalibrationPhase.guard && update.progress > 0,
      ),
      isTrue,
    );
    expect(promptsBeforePunch.last.phase, CalibrationPhase.extension);
    expect(promptsBeforePunch.first.secondsRemaining, 3);
    await feed(3010, 90, 30);
    await tester.pumpAndSettle();
    expect(find.text('Guard calibrated'), findsOneWidget);
    final terminal = calls.lastWhere(
      (call) => call.method == 'calibrationState',
    );
    expect(
      CalibrationUpdate.fromJson(
        jsonDecode(terminal.arguments['json'] as String)
            as Map<String, dynamic>,
      ).phase,
      CalibrationPhase.complete,
    );
    expect(
      calls.indexOf(terminal),
      greaterThan(calls.indexWhere((call) => call.method == 'saveCalibration')),
    );
    final calibration = calls.firstWhere(
      (call) => call.method == 'saveCalibration',
    );
    expect(
      jsonDecode(calibration.arguments['json'] as String)['wrist'],
      'left',
    );

    await tester.ensureVisible(find.text('Start'));
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    await feed(4000, 500, 0);
    await feed(4500, 110, 4 * standardGravity);
    await feed(4610, 60, -4 * standardGravity);
    await feed(4670, 80, 0);
    await tester.pumpAndSettle();
    expect(find.text('jab'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    final event = calls.singleWhere((call) => call.method == 'punch');
    expect(jsonDecode(event.arguments['json'] as String)['type'], 'jab');
    final live = calls.lastWhere((call) => call.method == 'practiceState');
    final update = PracticeUpdate.fromJson(
      jsonDecode(live.arguments['json'] as String) as Map<String, dynamic>,
    );
    expect(update.count, 1);
    expect(update.lastType, 'jab');
    expect(update.phase, PracticePhase.active);
    await tester.ensureVisible(find.text('Finish'));
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(find.text('Last practice: 1 punches'), findsOneWidget);
    final finished = calls.lastWhere((call) => call.method == 'practiceState');
    expect(
      PracticeUpdate.fromJson(
        jsonDecode(finished.arguments['json'] as String)
            as Map<String, dynamic>,
      ).phase,
      PracticePhase.complete,
    );
    await tester.pumpWidget(const SizedBox());
  });
}
