import 'package:flutter_test/flutter_test.dart';
import 'package:punch_core/punch_core.dart';
import 'package:punch_tracker/speed_benchmarks.dart';
import 'package:punch_tracker/training.dart';

TrainingEntry detected(
  String type,
  DateTime at,
  int t,
  double speed, {
  Wrist wrist = Wrist.left,
  bool outlier = false,
}) => TrainingEntry.detected(
  PunchEvent(
    sessionId: 'practice-${at.microsecondsSinceEpoch}',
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
  ),
  receivedAt: at,
);

void main() {
  test('reference values are specific to published punch and cohort', () {
    final jab = speedStudies(SpeedPunch.jab);
    expect(jab[0].lower.mean, 6.9);
    expect(jab[1].higher.mean, 7.162);
    expect(speedStudies(SpeedPunch.rearHook)[1].higher.mean, 11.2);
    expect(speedStudies(SpeedPunch.cross)[1].lower.mean, 8.1);
    expect(speedStudies(SpeedPunch.unknown), isEmpty);
    expect(speedStudies(SpeedPunch.leadHook), isEmpty);
  });

  test(
    'progress compares equal periods with the same punch type and wrist',
    () {
      final now = DateTime(2026, 12, 20, 12);
      final prior = DateTime(2026, 12, 13, 12);
      final entries = [
        detected('jab', now, 1, 6),
        detected('jab', prior, 2, 5),
        detected('cross', now, 3, 10),
        detected('unknown', now, 4, 11),
        detected('jab', now, 5, 10, wrist: Wrist.right),
        detected('jab', now, 6, 15, outlier: true),
      ];
      final progress = SpeedProgress(
        entries,
        now: now,
        days: 7,
        punch: SpeedPunch.jab,
        wrist: Wrist.left,
      );
      expect(progress.samples, 1);
      expect(progress.previousSamples, 1);
      expect(progress.changePercent, closeTo(20, .0001));
      expect(
        SpeedProgress(
          entries,
          now: now,
          days: 7,
          punch: SpeedPunch.rearHook,
        ).changePercent,
        isNull,
      );
    },
  );
}
