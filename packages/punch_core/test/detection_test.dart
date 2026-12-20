import 'dart:math' as math;

import 'package:punch_core/punch_core.dart';
import 'package:test/test.dart';

const g = Vec3(0, 0, standardGravity);
const axis = Vec3(1, 0, 0);

class Feed {
  Feed(this.detector);
  final PunchDetector detector;
  final results = <DetectedPunch>[];
  double t = 0;
  void samples(
    int ms,
    Vec3 linear, [
    Vec3 gyro = Vec3.zero,
    Vec3 gravity = g,
    double? maxRangeG,
  ]) {
    for (var i = 0; i < ms; i += 10) {
      final punch = detector.add(
        SensorSample(
          tMs: t,
          acceleration: gravity + linear,
          gyroscope: gyro,
          maxRangeG: maxRangeG,
        ),
      );
      if (punch != null) results.add(punch);
      t += 10;
    }
  }

  void guard([int ms = 500]) => samples(ms, Vec3.zero);
  void straight({double magnitude = 4, double? range}) {
    samples(110, axis * (magnitude * standardGravity), Vec3.zero, g, range);
    samples(60, axis * (-magnitude * standardGravity), Vec3.zero, g, range);
    guard(80);
  }
}

PunchDetector detector({
  Wrist wrist = Wrist.left,
  Stance stance = Stance.orthodox,
  DetectorConfig config = const DetectorConfig(),
}) => PunchDetector(
  calibration: GuardCalibration(
    wrist: wrist,
    guardGravity: g,
    forearmAxis: axis,
  ),
  stance: stance,
  config: config,
);

void main() {
  test(
    'clean straight: jab, pre-deceleration speed, duration, acceleration',
    () {
      final feed = Feed(detector())
        ..guard()
        ..straight();
      final punch = feed.results.single;
      expect(punch.shape, PunchShape.straight);
      expect(punch.type, 'jab');
      expect(punch.features.speedMs, closeTo(3.9, .5));
      expect(punch.features.peakG, closeTo(4, .05));
      expect(punch.features.durationMs, inInclusiveRange(100, 170));
      expect(punch.features.decelerationObserved, true);
      expect(punch.features.clipped, false);
    },
  );

  test('straight with a deceleration spike flags clipping and speed clamp', () {
    final feed = Feed(detector(config: const DetectorConfig(maxSpeedMs: 3)))
      ..guard()
      ..straight(magnitude: 8, range: 8);
    final punch = feed.results.single;
    expect(punch.features.clipped, true);
    expect(punch.features.speedMs, 3);
    expect(punch.features.speedOutlier, true);
  });

  test('clean hook: lateral motion and rotation about gravity', () {
    final feed = Feed(detector())..guard();
    feed.samples(100, const Vec3(0, 40, 0), const Vec3(0, 0, 8));
    feed.samples(80, const Vec3(0, -35, 0), const Vec3(0, 0, 6));
    feed.guard(80);
    final punch = feed.results.single;
    expect(punch.shape, PunchShape.hook);
    expect(punch.type, 'lead hook');
    expect(punch.features.dominantRotationAxis, 'z');
    expect(punch.features.mirroredHookRotation, greaterThan(0));
    expect(punch.features.durationMs, inInclusiveRange(90, 180));
  });

  test('uppercut: upward acceleration, horizontal rotation', () {
    final feed = Feed(detector())..guard();
    // Integrate the device orientation around X while generating an
    // upward impulse in its moving frame.
    var angle = 0.0;
    for (var i = 0; i < 20; i++) {
      angle += .04;
      final gravity = Vec3(
        0,
        math.sin(angle) * standardGravity,
        math.cos(angle) * standardGravity,
      );
      feed.samples(
        10,
        gravity.unit * (i < 12 ? 40 : -30),
        const Vec3(4, 0, 0),
        gravity,
      );
    }
    feed.samples(
      410,
      Vec3.zero,
      Vec3.zero,
      Vec3(
        0,
        math.sin(angle) * standardGravity,
        math.cos(angle) * standardGravity,
      ),
    );
    expect(feed.results.single.shape, PunchShape.uppercut);
  });

  test('noise and slow arm raise do not trigger', () {
    final feed = Feed(detector())..guard();
    final random = math.Random(5);
    for (var i = 0; i < 500; i++) {
      feed.samples(
        10,
        Vec3(
          random.nextDouble() - .5,
          random.nextDouble() - .5,
          random.nextDouble() - .5,
        ),
      );
    }
    for (var i = 0; i < 150; i++) {
      final angle = i * .006;
      feed.samples(
        10,
        Vec3.zero,
        const Vec3(0, .6, 0),
        Vec3(
          -math.sin(angle) * standardGravity,
          0,
          math.cos(angle) * standardGravity,
        ),
      );
    }
    expect(feed.results, isEmpty);
  });

  test('guard hold and refractory prevent early or repeated triggers', () {
    final feed = Feed(detector())
      ..guard(100)
      ..straight();
    expect(feed.results, isEmpty);
    feed.guard();
    feed.straight();
    feed.straight();
    expect(feed.results, hasLength(1));
    feed.guard();
    feed.straight();
    expect(feed.results, hasLength(2));
  });

  test('combinations can rearm before a full guard hold', () {
    for (final allow in [true, false]) {
      final feed =
          Feed(
              detector(
                config: DetectorConfig(
                  allowCombinations: allow,
                  guardHoldMs: 600,
                ),
              ),
            )
            ..guard(800)
            ..straight()
            ..guard(220)
            ..straight();
      expect(feed.results, hasLength(allow ? 2 : 1));
    }
  });

  test('labels for lead/rear and mirrored wrist rotation', () {
    expect(
      labelPunch(PunchShape.straight, Wrist.right, Stance.southpaw),
      'jab',
    );
    expect(
      labelPunch(PunchShape.straight, Wrist.left, Stance.southpaw),
      'cross',
    );
    expect(
      labelPunch(PunchShape.uppercut, Wrist.right, Stance.orthodox),
      'rear uppercut',
    );
    final feed = Feed(detector(wrist: Wrist.right))..guard();
    feed.samples(100, const Vec3(0, 40, 0), const Vec3(0, 0, -8));
    feed.samples(80, const Vec3(0, -35, 0), const Vec3(0, 0, -6));
    feed.guard(80);
    expect(feed.results.single.type, 'rear hook');
    expect(feed.results.single.features.mirroredHookRotation, greaterThan(0));
  });

  test('calibrate guard and derive forearm axis from motion, per wrist', () {
    final calibrator = GuardCalibrator(Wrist.right);
    for (var i = 0; i <= 300; i++) {
      calibrator.add(
        SensorSample(tMs: i * 10.0, acceleration: g, gyroscope: Vec3.zero),
      );
    }
    expect(calibrator.stage, CalibrationStage.extension);
    for (var i = 301; i <= 309; i++) {
      calibrator.add(
        SensorSample(
          tMs: i * 10.0,
          acceleration: g + const Vec3(0, -30, 0),
          gyroscope: Vec3.zero,
        ),
      );
    }
    final calibration = calibrator.result!;
    expect(calibration.wrist, Wrist.right);
    expect(calibration.forearmAxis.y, closeTo(-1, .01));
    expect(
      GuardCalibration.fromJson(calibration.toJson()).forearmAxis.y,
      closeTo(-1, .01),
    );
  });

  test('config round trip and version validation', () {
    final config = DetectorConfig.fromJson(
      const DetectorConfig(triggerG: 3).toJson(),
    );
    expect(config.triggerG, 3);
    expect(config.guardHoldMs, 300);
    expect(() => DetectorConfig.fromJson({'v': 2}), throwsFormatException);
    expect(
      () => DetectorConfig.fromJson({'v': 1, 'triggerG': 0}),
      throwsFormatException,
    );
  });

  test('a large sensor gap discards incomplete punch', () {
    final feed = Feed(detector())
      ..guard()
      ..samples(80, axis * 40);
    feed.t += 500;
    feed.guard();
    expect(feed.results, isEmpty);
  });
}
