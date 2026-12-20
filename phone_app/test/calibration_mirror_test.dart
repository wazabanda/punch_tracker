import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:punch_core/punch_core.dart';
import 'package:punch_tracker/main.dart';

void main() {
  testWidgets(
    'phone mirrors calibration from live messages and status snapshots',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const channel = MethodChannel('punch_tracker/wear');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final awake = <bool>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'nodes') {
          return [
            {'id': 'watch', 'name': 'Galaxy Watch4'},
          ];
        }
        if (call.method == 'history' || call.method == 'recordings') return [];
        if (call.method == 'keepScreenOn') {
          awake.add(call.arguments['enabled'] as bool);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      Future<void> receive(
        CalibrationUpdate update, {
        bool snapshot = false,
      }) async {
        final payload = snapshot
            ? {'v': 1, 'calibration': update.toJson()}
            : update.toJson();
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('message', {
              'node': 'watch',
              'path': snapshot ? WearPath.status : WearPath.calibrationStatus,
              'payload': jsonEncode(payload),
            }),
          ),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      CalibrationUpdate update(
        int revision,
        CalibrationPhase phase,
        double progress,
      ) => CalibrationUpdate(
        id: 100,
        revision: revision,
        wrist: Wrist.right,
        phase: phase,
        progress: progress,
      );

      await tester.pumpWidget(const PunchTracker());
      await tester.pumpAndSettle();
      // A historical completion should not interrupt a newly opened app.
      await receive(
        const CalibrationUpdate(
          id: 99,
          revision: 4,
          wrist: Wrist.left,
          phase: CalibrationPhase.complete,
          progress: 1,
        ),
        snapshot: true,
      );
      expect(find.text('Punch counter'), findsOneWidget);
      await receive(update(0, CalibrationPhase.guard, 0));
      expect(find.text('Hold your guard'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(awake.last, true);

      await receive(update(1, CalibrationPhase.guard, .7));
      expect(find.text('1'), findsOneWidget);
      await receive(update(2, CalibrationPhase.extension, 0));
      expect(find.text('Throw one straight'), findsOneWidget);
      expect(find.textContaining('right fist'), findsOneWidget);

      // A delayed periodic status cannot regress the instruction.
      await receive(update(1, CalibrationPhase.guard, .7), snapshot: true);
      expect(find.text('Throw one straight'), findsOneWidget);
      // The periodic status recovers a missed final message.
      await receive(update(4, CalibrationPhase.complete, 1), snapshot: true);
      expect(find.text('Calibration saved'), findsOneWidget);
      expect(awake.last, false);
      await tester.ensureVisible(find.text('Done'));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Punch counter'), findsOneWidget);
      await receive(update(4, CalibrationPhase.complete, 1), snapshot: true);
      expect(find.text('Punch counter'), findsOneWidget);
      Future<void> practice(
        int revision,
        int count,
        PracticePhase phase,
      ) async {
        final update = PracticeUpdate(
          id: 101,
          revision: revision,
          wrist: Wrist.right,
          phase: phase,
          count: count,
          elapsedSec: count * 2,
          inGuard: true,
          lastType: count == 0 ? null : 'jab',
          lastSpeedMs: count == 0 ? null : 5.2,
        );
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('message', {
              'node': 'watch',
              'path': WearPath.practiceStatus,
              'payload': jsonEncode(update.toJson()),
            }),
          ),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      await practice(0, 0, PracticePhase.active);
      expect(find.text('● LIVE PRACTICE'), findsOneWidget);
      expect(awake.last, true);
      await practice(1, 3, PracticePhase.active);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('5.2 m/s'), findsOneWidget);
      expect(tester.getCenter(find.text('3')).dx, closeTo(195, 1));
      await receive(update(4, CalibrationPhase.complete, 1), snapshot: true);
      expect(find.text('● LIVE PRACTICE'), findsOneWidget);
      await practice(2, 3, PracticePhase.complete);
      expect(find.text('PRACTICE COMPLETE'), findsOneWidget);
      expect(awake.last, false);
      await tester.ensureVisible(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Punch counter'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
