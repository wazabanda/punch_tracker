import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:punch_core/punch_core.dart';
import 'package:punch_tracker/training.dart';

PunchEvent punch(
  DateTime start,
  int t, {
  double speed = 5,
  Wrist wrist = Wrist.left,
  bool outlier = false,
  String type = 'jab',
}) => PunchEvent(
  sessionId: 'practice-${start.microsecondsSinceEpoch}',
  roundIndex: 0,
  tWatchMs: t,
  wrist: wrist,
  type: type,
  speedMs: speed,
  peakG: 4,
  clipped: false,
  peakGyroDps: 100,
  durationMs: 150,
  sourceId: 'watch',
  speedOutlier: outlier,
);

void main() {
  test(
    'history groups delayed watch events by practice day and manual counts by tap day',
    () {
      final now = DateTime(2026, 12, 20, 12);
      final yesterday = DateTime(2026, 12, 19, 18);
      final delayed = punch(yesterday, 123);
      final manual = TrainingEntry.fromStored({
        'payload': jsonEncode({
          'v': 1,
          'manual': true,
          'id': 'm1',
          'occurredAtMs': now.millisecondsSinceEpoch,
        }),
        'savedAtMs': now.millisecondsSinceEpoch,
      });
      final entries = [
        TrainingEntry.fromStored({
          'payload': jsonEncode({
            ...delayed.toJson(),
            'sourceId': delayed.sourceId,
          }),
          'savedAtMs': now.millisecondsSinceEpoch,
        }),
        TrainingEntry.detected(
          punch(now, 10, speed: 7, wrist: Wrist.right, type: 'cross'),
          receivedAt: now,
        ),
        TrainingEntry.detected(
          punch(now, 20, speed: 15, outlier: true),
          receivedAt: now,
        ),
        manual,
      ];
      final stats = TrainingStats(entries, now: now, days: 7);
      expect(stats.buckets[5].count, 1);
      expect(stats.buckets[6].count, 3);
      expect(stats.count, 4);
      expect(stats.manualCount, 1);
      expect(stats.averageSpeed, 6);
      expect(stats.topSpeed, 7);
      expect(stats.mix, {'Jabs': 2, 'Crosses': 1, 'Manual': 1});
      expect(
        TrainingStats(entries, now: now, days: 7, wrist: Wrist.right).count,
        1,
      );
      expect(latestDetected(entries)!.punch!.tWatchMs, 20);
    },
  );
}
