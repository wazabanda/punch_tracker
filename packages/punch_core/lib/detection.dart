import 'dart:math' as math;

import 'package:punch_core/punch_core.dart' show Wrist, Stance;

const standardGravity = 9.80665;

class Vec3 {
  const Vec3(this.x, this.y, this.z);
  static const zero = Vec3(0, 0, 0);
  final double x, y, z;

  factory Vec3.fromList(List<dynamic> values) => Vec3(
    (values[0] as num).toDouble(),
    (values[1] as num).toDouble(),
    (values[2] as num).toDouble(),
  );

  List<double> toList() => [x, y, z];
  Vec3 operator +(Vec3 other) => Vec3(x + other.x, y + other.y, z + other.z);
  Vec3 operator -(Vec3 other) => Vec3(x - other.x, y - other.y, z - other.z);
  Vec3 operator *(double scale) => Vec3(x * scale, y * scale, z * scale);
  double dot(Vec3 other) => x * other.x + y * other.y + z * other.z;
  Vec3 cross(Vec3 other) => Vec3(
    y * other.z - z * other.y,
    z * other.x - x * other.z,
    x * other.y - y * other.x,
  );
  double get energy => dot(this);
  double get norm => math.sqrt(energy);
  Vec3 get unit => norm > 1e-9 ? this * (1 / norm) : zero;
  bool get finite => x.isFinite && y.isFinite && z.isFinite;
  double get maxAxis => math.max(x.abs(), math.max(y.abs(), z.abs()));
  double angleTo(Vec3 other) {
    if (norm < 1e-9 || other.norm < 1e-9) return 180;
    return math.acos(unit.dot(other.unit).clamp(-1.0, 1.0)) * 180 / math.pi;
  }
}

/// Android raw accelerometer in m/s², gyro in rad/s, monotonic milliseconds.
class SensorSample {
  const SensorSample({
    required this.tMs,
    required this.acceleration,
    required this.gyroscope,
    this.maxRangeG,
    this.clipped = false,
  });
  final double tMs;
  final Vec3 acceleration;
  final Vec3 gyroscope;
  final double? maxRangeG;
  final bool clipped;

  bool get valid => tMs.isFinite && acceleration.finite && gyroscope.finite;
  bool get accelerationClipped =>
      clipped ||
      (maxRangeG != null &&
          maxRangeG! > 0 &&
          acceleration.maxAxis >= .95 * maxRangeG! * standardGravity);
}

/// Versioned, configurable thresholds. Rotation energy uses gyro in rad/s
/// and linear acceleration in g, so the ratio is a heuristic rather than power.
class DetectorConfig {
  const DetectorConfig({
    this.guardAngleDeg = 25,
    this.guardHoldMs = 300,
    this.triggerG = 2.5,
    this.windowMs = 400,
    this.refractoryMs = 200,
    this.allowCombinations = true,
    this.combinationGraceMs = 1200,
    this.gravityAlpha = .1,
    this.gravityTrustG = .25,
    this.returnG = .8,
    this.returnHoldMs = 35,
    this.minPunchMs = 65,
    this.maxSampleGapMs = 100,
    this.decelerationG = .5,
    this.straightAxialFraction = .65,
    this.straightRotationRatio = .8,
    this.hookRotationRatio = 1.2,
    this.hookVerticalFraction = .55,
    this.hookLateralFraction = .45,
    this.uppercutUpFraction = .45,
    this.uppercutHorizontalFraction = .5,
    this.uppercutRotationRatio = .25,
    this.maxSpeedMs = 15,
  });

  final double guardAngleDeg,
      triggerG,
      gravityAlpha,
      gravityTrustG,
      returnG,
      decelerationG,
      straightAxialFraction,
      straightRotationRatio,
      hookRotationRatio,
      hookVerticalFraction,
      hookLateralFraction,
      uppercutUpFraction,
      uppercutHorizontalFraction,
      uppercutRotationRatio,
      maxSpeedMs;
  final int guardHoldMs,
      windowMs,
      refractoryMs,
      combinationGraceMs,
      returnHoldMs,
      minPunchMs,
      maxSampleGapMs;
  final bool allowCombinations;

  factory DetectorConfig.fromJson(Map<String, dynamic> json) {
    if (json['v'] != 1) {
      throw const FormatException('Unknown detector config version');
    }
    final defaults = const DetectorConfig().toJson();
    final values = {...defaults, ...json};
    double number(String key) {
      final value = values[key];
      if (value is! num || !value.isFinite) {
        throw FormatException('Invalid $key');
      }
      return value.toDouble();
    }

    int integer(String key) {
      final value = number(key);
      if (value != value.roundToDouble()) throw FormatException('Invalid $key');
      return value.toInt();
    }

    final config = DetectorConfig(
      guardAngleDeg: number('guardAngleDeg'),
      guardHoldMs: integer('guardHoldMs'),
      triggerG: number('triggerG'),
      windowMs: integer('windowMs'),
      refractoryMs: integer('refractoryMs'),
      allowCombinations: values['allowCombinations'] as bool,
      combinationGraceMs: integer('combinationGraceMs'),
      gravityAlpha: number('gravityAlpha'),
      gravityTrustG: number('gravityTrustG'),
      returnG: number('returnG'),
      returnHoldMs: integer('returnHoldMs'),
      minPunchMs: integer('minPunchMs'),
      maxSampleGapMs: integer('maxSampleGapMs'),
      decelerationG: number('decelerationG'),
      straightAxialFraction: number('straightAxialFraction'),
      straightRotationRatio: number('straightRotationRatio'),
      hookRotationRatio: number('hookRotationRatio'),
      hookVerticalFraction: number('hookVerticalFraction'),
      hookLateralFraction: number('hookLateralFraction'),
      uppercutUpFraction: number('uppercutUpFraction'),
      uppercutHorizontalFraction: number('uppercutHorizontalFraction'),
      uppercutRotationRatio: number('uppercutRotationRatio'),
      maxSpeedMs: number('maxSpeedMs'),
    );
    config.validate();
    return config;
  }

  void validate() {
    final values = toJson().values.whereType<num>();
    if (values.any((value) => !value.isFinite || value < 0) ||
        guardAngleDeg <= 0 ||
        guardAngleDeg > 180 ||
        triggerG <= returnG ||
        returnG <= 0 ||
        gravityAlpha <= 0 ||
        gravityAlpha > 1 ||
        windowMs < minPunchMs ||
        minPunchMs <= 0 ||
        windowMs > 2000 ||
        maxSampleGapMs <= 0 ||
        maxSpeedMs <= 0 ||
        [
          straightAxialFraction,
          hookVerticalFraction,
          hookLateralFraction,
          uppercutUpFraction,
          uppercutHorizontalFraction,
        ].any((v) => v > 1)) {
      throw const FormatException('Detector thresholds are out of range');
    }
  }

  Map<String, Object> toJson() => {
    'v': 1,
    'guardAngleDeg': guardAngleDeg,
    'guardHoldMs': guardHoldMs,
    'triggerG': triggerG,
    'windowMs': windowMs,
    'refractoryMs': refractoryMs,
    'allowCombinations': allowCombinations,
    'combinationGraceMs': combinationGraceMs,
    'gravityAlpha': gravityAlpha,
    'gravityTrustG': gravityTrustG,
    'returnG': returnG,
    'returnHoldMs': returnHoldMs,
    'minPunchMs': minPunchMs,
    'maxSampleGapMs': maxSampleGapMs,
    'decelerationG': decelerationG,
    'straightAxialFraction': straightAxialFraction,
    'straightRotationRatio': straightRotationRatio,
    'hookRotationRatio': hookRotationRatio,
    'hookVerticalFraction': hookVerticalFraction,
    'hookLateralFraction': hookLateralFraction,
    'uppercutUpFraction': uppercutUpFraction,
    'uppercutHorizontalFraction': uppercutHorizontalFraction,
    'uppercutRotationRatio': uppercutRotationRatio,
    'maxSpeedMs': maxSpeedMs,
  };
}

/// Calibrated accelerometer gravity component in guard and the positive
/// forearm direction in watch coordinates learned from a straight extension.
class GuardCalibration {
  GuardCalibration({
    required this.wrist,
    required this.guardGravity,
    required Vec3 forearmAxis,
  }) : forearmAxis = forearmAxis.unit {
    if (!guardGravity.finite ||
        guardGravity.norm < standardGravity * .5 ||
        !forearmAxis.finite ||
        forearmAxis.norm < .1) {
      throw const FormatException('Invalid guard calibration');
    }
  }
  final Wrist wrist;
  final Vec3 guardGravity, forearmAxis;

  factory GuardCalibration.fromJson(Map<String, dynamic> json) {
    if (json['v'] != 1) {
      throw const FormatException('Unknown calibration version');
    }
    return GuardCalibration(
      wrist: Wrist.values.byName(json['wrist'] as String),
      guardGravity: Vec3.fromList(json['guardGravity'] as List),
      forearmAxis: Vec3.fromList(json['forearmAxis'] as List),
    );
  }

  Map<String, Object> toJson() => {
    'v': 1,
    'wrist': wrist.name,
    'guardGravity': guardGravity.toList(),
    'forearmAxis': forearmAxis.toList(),
  };
}

/// Complementary filter: rotate the previous gravity estimate using gyro,
/// then gently correct toward the accelerometer during low-dynamic movement.
class GravityFilter {
  GravityFilter(this.config);
  final DetectorConfig config;
  Vec3? _gravity;
  double? _lastMs;
  Vec3 get estimate => _gravity ?? Vec3.zero;

  void reset([Vec3? gravity]) {
    _gravity = gravity;
    _lastMs = null;
  }

  Vec3 add(SensorSample sample) {
    final previous = _lastMs;
    _lastMs = sample.tMs;
    if (_gravity == null ||
        (previous != null && sample.tMs - previous > config.maxSampleGapMs)) {
      _gravity = sample.acceleration.unit * standardGravity;
      return estimate;
    }
    if (previous == null) return estimate;
    final dt = (sample.tMs - previous) / 1000;
    if (dt <= 0) return estimate;
    final omega = sample.gyroscope;
    final angle = omega.norm * dt;
    final axis = omega.unit;
    final g = estimate;
    // A stationary world vector rotates opposite the watch's rotation.
    var predicted =
        g * math.cos(angle) -
        axis.cross(g) * math.sin(angle) +
        axis * (axis.dot(g) * (1 - math.cos(angle)));
    final difference = (sample.acceleration - predicted).norm;
    final nearRestMagnitude =
        (sample.acceleration.norm - standardGravity).abs() <
        config.gravityTrustG * standardGravity;
    if (nearRestMagnitude &&
        (difference < config.gravityTrustG * standardGravity ||
            omega.norm < .35) &&
        !sample.accelerationClipped) {
      final alpha = (1 - math.pow(1 - config.gravityAlpha, dt / .01))
          .toDouble();
      predicted = predicted * (1 - alpha) + sample.acceleration * alpha;
    }
    _gravity = predicted.unit * standardGravity;
    return estimate;
  }
}

enum CalibrationStage { guard, extension, complete }

/// A stationary hold alone cannot determine the direction along the forearm.
/// Learn it from the first impulse of a deliberate straight extension.
class GuardCalibrator {
  GuardCalibrator(this.wrist, {this.holdMs = 3000});
  final Wrist wrist;
  final int holdMs;
  CalibrationStage stage = CalibrationStage.guard;
  GuardCalibration? result;
  double progress = 0;
  double? _start, _last, _extensionStart;
  Vec3 _guardSum = Vec3.zero, _axisSum = Vec3.zero;
  int _guardCount = 0, _axisCount = 0;
  Vec3? _guard;
  double _axisMagnitudeSum = 0;
  final _filter = GravityFilter(const DetectorConfig());

  void add(SensorSample sample) {
    if (!sample.valid || stage == CalibrationStage.complete) return;
    final previous = _last;
    if (previous != null && sample.tMs <= previous) return;
    _last = sample.tMs;
    if (previous != null && sample.tMs - previous > 100) {
      _start = null;
      _guardSum = Vec3.zero;
      _guardCount = 0;
      _clearExtension();
      _filter.reset(_guard);
    }
    if (stage == CalibrationStage.guard) {
      final stationary =
          (sample.acceleration.norm - standardGravity).abs() <
              .2 * standardGravity &&
          sample.gyroscope.norm < .4 &&
          !sample.accelerationClipped;
      if (!stationary) {
        _start = null;
        _guardSum = Vec3.zero;
        _guardCount = 0;
        progress = 0;
        return;
      }
      _start ??= sample.tMs;
      _guardSum += sample.acceleration;
      _guardCount++;
      progress = ((sample.tMs - _start!) / holdMs).clamp(0.0, 1.0);
      if (progress >= 1) {
        _guard = _guardSum * (1 / _guardCount);
        _filter.reset(_guard);
        stage = CalibrationStage.extension;
        progress = 0;
      }
      return;
    }
    final gravity = _filter.add(sample);
    final linear = sample.acceleration - gravity;
    if (_extensionStart == null) {
      if (linear.norm < 1.2 * standardGravity || sample.accelerationClipped) {
        return;
      }
      _extensionStart = sample.tMs;
    }
    if (sample.tMs - _extensionStart! < 60 &&
        linear.norm > .6 * standardGravity &&
        !sample.accelerationClipped &&
        (_axisCount == 0 || _axisSum.unit.dot(linear.unit) > .5)) {
      _axisSum += linear;
      _axisMagnitudeSum += linear.norm;
      _axisCount++;
      progress = ((sample.tMs - _extensionStart!) / 60).clamp(0.0, 1.0);
    } else if (_axisCount >= 3 && _axisSum.norm / _axisMagnitudeSum > .75) {
      result = GuardCalibration(
        wrist: wrist,
        guardGravity: _guard!,
        forearmAxis: _axisSum,
      );
      stage = CalibrationStage.complete;
      progress = 1;
    } else {
      _clearExtension();
    }
  }

  void _clearExtension() {
    _extensionStart = null;
    _axisSum = Vec3.zero;
    _axisCount = 0;
    _axisMagnitudeSum = 0;
    progress = 0;
  }
}

enum PunchShape { straight, hook, uppercut, unknown }

enum DetectorState { outOfGuard, inGuard, punching, refractory }

class PunchFeatures {
  const PunchFeatures({
    required this.peakG,
    required this.clipped,
    required this.peakGyroDps,
    required this.dominantRotationAxis,
    required this.rotationRatio,
    required this.axialFraction,
    required this.lateralFraction,
    required this.upwardFraction,
    required this.verticalRotationFraction,
    required this.horizontalRotationFraction,
    required this.mirroredHookRotation,
    required this.durationMs,
    required this.speedMs,
    required this.speedOutlier,
    required this.decelerationObserved,
  });
  final double peakG,
      peakGyroDps,
      rotationRatio,
      axialFraction,
      lateralFraction,
      upwardFraction,
      verticalRotationFraction,
      horizontalRotationFraction,
      mirroredHookRotation,
      speedMs;
  final bool clipped, speedOutlier, decelerationObserved;
  final int durationMs;
  final String dominantRotationAxis;

  Map<String, Object> toJson() => {
    'peakG': peakG,
    'clipped': clipped,
    'peakGyroDps': peakGyroDps,
    'dominantRotationAxis': dominantRotationAxis,
    'rotationRatio': rotationRatio,
    'axialFraction': axialFraction,
    'lateralFraction': lateralFraction,
    'upwardFraction': upwardFraction,
    'verticalRotationFraction': verticalRotationFraction,
    'horizontalRotationFraction': horizontalRotationFraction,
    'mirroredHookRotation': mirroredHookRotation,
    'durationMs': durationMs,
    'speedMs': speedMs,
    'speedOutlier': speedOutlier,
    'decelerationObserved': decelerationObserved,
  };
}

/// A classifier can later replace these rules with a trained model.
abstract interface class PunchClassifier {
  PunchShape classify(PunchFeatures features);
}

class RuleBasedClassifier implements PunchClassifier {
  const RuleBasedClassifier(this.config);
  final DetectorConfig config;

  @override
  PunchShape classify(PunchFeatures f) {
    if (f.upwardFraction >= config.uppercutUpFraction &&
        f.horizontalRotationFraction >= config.uppercutHorizontalFraction &&
        f.rotationRatio >= config.uppercutRotationRatio) {
      return PunchShape.uppercut;
    }
    if (f.rotationRatio >= config.hookRotationRatio &&
        f.verticalRotationFraction >= config.hookVerticalFraction &&
        f.lateralFraction >= config.hookLateralFraction) {
      return PunchShape.hook;
    }
    if (f.rotationRatio <= config.straightRotationRatio &&
        f.axialFraction >= config.straightAxialFraction) {
      return PunchShape.straight;
    }
    return PunchShape.unknown;
  }
}

String labelPunch(PunchShape shape, Wrist wrist, Stance stance) {
  final lead = (wrist == Wrist.left) == (stance == Stance.orthodox);
  return switch (shape) {
    PunchShape.straight => lead ? 'jab' : 'cross',
    PunchShape.hook => lead ? 'lead hook' : 'rear hook',
    PunchShape.uppercut => lead ? 'lead uppercut' : 'rear uppercut',
    PunchShape.unknown => 'unknown',
  };
}

class DetectedPunch {
  const DetectedPunch({
    required this.tMs,
    required this.shape,
    required this.type,
    required this.features,
  });
  final double tMs;
  final PunchShape shape;
  final String type;
  final PunchFeatures features;
}

class _Frame {
  const _Frame(this.sample, this.linear, this.gravity);
  final SensorSample sample;
  final Vec3 linear, gravity;
}

class PunchDetector {
  PunchDetector({
    required this.calibration,
    required this.stance,
    this.config = const DetectorConfig(),
    PunchClassifier? classifier,
  }) : classifier = classifier ?? RuleBasedClassifier(config),
       _filter = GravityFilter(config) {
    config.validate();
  }

  final GuardCalibration calibration;
  final Stance stance;
  final DetectorConfig config;
  final PunchClassifier classifier;
  final GravityFilter _filter;
  final List<_Frame> _buffer = [];
  double? _lastMs, _guardSince, _returnSince, _completedAt;
  bool _canTrigger = true;
  bool inGuard = false;
  DetectorState state = DetectorState.outOfGuard;

  Vec3 get gravity => _filter.estimate;

  void reset() {
    _lastMs = null;
    _guardSince = null;
    _returnSince = null;
    _completedAt = null;
    _buffer.clear();
    _canTrigger = true;
    inGuard = false;
    state = DetectorState.outOfGuard;
    _filter.reset();
  }

  DetectedPunch? add(SensorSample sample) {
    if (!sample.valid) return null;
    final last = _lastMs;
    if (last != null && sample.tMs <= last) return null;
    if (last != null && sample.tMs - last > config.maxSampleGapMs) reset();
    _lastMs = sample.tMs;
    final g = _filter.add(sample);
    final linear = sample.acceleration - g;
    final magnitude = linear.norm / standardGravity;
    final wasInGuard = inGuard;
    final nearGuard =
        g.angleTo(calibration.guardGravity) < config.guardAngleDeg;
    if (nearGuard && magnitude < config.returnG) {
      _guardSince ??= sample.tMs;
      if (sample.tMs - _guardSince! >= config.guardHoldMs) inGuard = true;
    } else {
      _guardSince = null;
      if (!nearGuard) inGuard = false;
    }

    final frame = _Frame(sample, linear, g);
    if (_buffer.isNotEmpty) {
      _buffer.add(frame);
      final elapsed = sample.tMs - _buffer.first.sample.tMs;
      if (nearGuard && magnitude < config.returnG) {
        _returnSince ??= sample.tMs;
      } else {
        _returnSince = null;
      }
      final returned =
          _returnSince != null &&
          sample.tMs - _returnSince! >= config.returnHoldMs;
      if (elapsed >= config.windowMs ||
          (elapsed >= config.minPunchMs && returned)) {
        return _finish();
      }
      return null;
    }

    if (magnitude < config.returnG) _canTrigger = true;
    final crossed = _canTrigger && magnitude >= config.triggerG;
    if (magnitude >= config.triggerG) _canTrigger = false;
    final sincePunch = _completedAt == null
        ? double.infinity
        : sample.tMs - _completedAt!;
    if (sincePunch < config.refractoryMs) {
      state = DetectorState.refractory;
      return null;
    }

    final combo =
        config.allowCombinations && sincePunch <= config.combinationGraceMs;
    state = inGuard ? DetectorState.inGuard : DetectorState.outOfGuard;
    if ((wasInGuard || inGuard || combo) && crossed) {
      _buffer.add(frame);
      _canTrigger = false;
      _returnSince = null;
      inGuard = false;
      _guardSince = null;
      state = DetectorState.punching;
    }
    return null;
  }

  Stream<DetectedPunch> detect(Stream<SensorSample> samples) async* {
    await for (final sample in samples) {
      final result = add(sample);
      if (result != null) yield result;
    }
  }

  DetectedPunch _finish() {
    final first = _buffer.first.sample.tMs;
    final end = _buffer.last.sample.tMs;
    final features = _features(_buffer, calibration, config);
    final shape = classifier.classify(features);
    _buffer.clear();
    _completedAt = end;
    _returnSince = null;
    state = DetectorState.refractory;
    return DetectedPunch(
      tMs: first,
      shape: shape,
      type: labelPunch(shape, calibration.wrist, stance),
      features: features,
    );
  }
}

PunchFeatures _features(
  List<_Frame> frames,
  GuardCalibration calibration,
  DetectorConfig config,
) {
  final forearm = calibration.forearmAxis;
  final launchDirection = frames.first.linear.unit;
  var peakG = 0.0,
      peakGyro = 0.0,
      linearEnergy = 0.0,
      gyroEnergy = 0.0,
      axialEnergy = 0.0,
      lateralEnergy = 0.0,
      upEnergy = 0.0,
      verticalEnergy = 0.0,
      signedRotation = 0.0,
      velocity = 0.0,
      peakVelocity = 0.0;
  var xEnergy = 0.0, yEnergy = 0.0, zEnergy = 0.0;
  var clipped = false, integrating = true, decelerationObserved = false;
  var decelTime = frames.last.sample.tMs, decelerationPeak = 0.0;
  var previousAxial = 0.0;
  var previousTime = frames.first.sample.tMs;
  for (final frame in frames) {
    final a = frame.linear;
    final gyro = frame.sample.gyroscope;
    final dt = (frame.sample.tMs - previousTime) / 1000;
    // At rest Android's accelerometer gravity component points physically up.
    final up = frame.gravity.unit;
    final axial = a.dot(forearm);
    final upward = a.dot(up);
    final vertical = gyro.dot(up);
    final weight = dt > 0 ? dt : 0.005;
    final aEnergy = a.energy * weight;
    linearEnergy += aEnergy;
    axialEnergy += axial * axial * weight;
    // Lateral: perpendicular to forward AND vertical when they are independent.
    final lateralAxis = forearm.cross(up).unit;
    final lateral = a.dot(lateralAxis);
    lateralEnergy += lateral * lateral * weight;
    upEnergy += math.max(0.0, upward) * math.max(0.0, upward) * weight;
    gyroEnergy += gyro.energy * weight;
    verticalEnergy += vertical * vertical * weight;
    signedRotation += vertical * weight;
    xEnergy += gyro.x * gyro.x * weight;
    yEnergy += gyro.y * gyro.y * weight;
    zEnergy += gyro.z * gyro.z * weight;
    peakG = math.max(peakG, a.norm / standardGravity);
    peakGyro = math.max(peakGyro, gyro.norm * 180 / math.pi);
    clipped |= frame.sample.accelerationClipped;
    final alongLaunch = a.dot(launchDirection);
    if (alongLaunch < -config.decelerationG * standardGravity) {
      integrating = false;
      decelerationObserved = true;
      if (alongLaunch < decelerationPeak) {
        decelerationPeak = alongLaunch;
        decelTime = frame.sample.tMs;
      }
    }
    if (integrating) {
      velocity = math.max(0.0, velocity + (previousAxial + axial) * .5 * dt);
      peakVelocity = math.max(peakVelocity, velocity);
    }
    previousAxial = axial;
    previousTime = frame.sample.tMs;
  }
  double fraction(double numerator, double denominator) =>
      denominator > 1e-9 ? (numerator / denominator).clamp(0.0, 1.0) : 0.0;
  return PunchFeatures(
    peakG: peakG,
    clipped: clipped,
    peakGyroDps: peakGyro,
    dominantRotationAxis: xEnergy >= yEnergy && xEnergy >= zEnergy
        ? 'x'
        : yEnergy >= zEnergy
        ? 'y'
        : 'z',
    rotationRatio: linearEnergy > 1e-9
        ? gyroEnergy * standardGravity * standardGravity / linearEnergy
        : 0,
    axialFraction: fraction(axialEnergy, linearEnergy),
    lateralFraction: fraction(lateralEnergy, linearEnergy),
    upwardFraction: fraction(upEnergy, linearEnergy),
    verticalRotationFraction: fraction(verticalEnergy, gyroEnergy),
    horizontalRotationFraction: fraction(
      gyroEnergy - verticalEnergy,
      gyroEnergy,
    ),
    mirroredHookRotation:
        signedRotation * (calibration.wrist == Wrist.right ? -1 : 1),
    durationMs: (decelTime - frames.first.sample.tMs).round(),
    speedMs: peakVelocity.clamp(0.0, config.maxSpeedMs),
    speedOutlier: peakVelocity > config.maxSpeedMs,
    decelerationObserved: decelerationObserved,
  );
}
