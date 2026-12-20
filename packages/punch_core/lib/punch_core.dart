export 'detection.dart';

/// The wrist wearing a sensor. Independent of the boxer's stance.
enum Wrist { left, right }

/// Version 1 paths shared by the companion and watch.
abstract final class WearPath {
  static const sessionStart = '/session/start';
  static const sessionStop = '/session/stop';
  static const roundStart = '/round/start';
  static const roundEnd = '/round/end';
  static const restStart = '/rest/start';
  static const configUpdate = '/config/update';
  static const calibrationStatus = '/calibration/status';
  static const practiceStatus = '/practice/status';
  static const punch = '/punch';
  static const punchAck = '/punch/ack';
  static const status = '/status';
  static const ping = '/debug/ping';
  static const requestRecordings = '/debug/request-recordings';
}

enum Stance { orthodox, southpaw }

class SessionConfig {
  const SessionConfig({
    required this.sessionId,
    required this.roundIndex,
    required this.wrist,
    required this.stance,
    required this.workSec,
    required this.restSec,
    required this.roundsTotal,
  });

  final String sessionId;
  final int roundIndex;
  final Wrist wrist;
  final Stance stance;
  final int workSec;
  final int restSec;
  final int roundsTotal;

  Map<String, Object> toJson() => {
    'v': 1,
    'sessionId': sessionId,
    'roundIndex': roundIndex,
    'wrist': wrist.name,
    'stance': stance.name,
    'workSec': workSec,
    'restSec': restSec,
    'roundsTotal': roundsTotal,
  };
}

class PunchEvent {
  const PunchEvent({
    required this.sessionId,
    required this.roundIndex,
    required this.tWatchMs,
    required this.wrist,
    required this.type,
    required this.speedMs,
    required this.peakG,
    required this.clipped,
    required this.peakGyroDps,
    required this.durationMs,
    required this.sourceId,
    this.speedOutlier = false,
  });

  factory PunchEvent.fromJson(Map<String, dynamic> json, String sourceId) {
    if (json['v'] != 1) throw const FormatException('Unknown punch version');
    return PunchEvent(
      sessionId: json['sessionId'] as String,
      roundIndex: json['roundIndex'] as int,
      tWatchMs: json['tWatchMs'] as int,
      wrist: Wrist.values.byName(json['wrist'] as String),
      type: json['type'] as String,
      speedMs: (json['speedMs'] as num).toDouble(),
      peakG: (json['peakG'] as num).toDouble(),
      clipped: json['clipped'] as bool,
      peakGyroDps: (json['peakGyroDps'] as num).toDouble(),
      durationMs: (json['durationMs'] as num).toDouble(),
      sourceId: sourceId,
      speedOutlier: json['speedOutlier'] == true,
    );
  }

  final String sessionId;
  final int roundIndex;
  final int tWatchMs;
  final Wrist wrist;
  final String type;
  final double speedMs;
  final double peakG;
  final bool clipped;
  final double peakGyroDps;
  final double durationMs;
  final String sourceId;
  final bool speedOutlier;

  Map<String, Object> toJson() => {
    'v': 1,
    'sessionId': sessionId,
    'roundIndex': roundIndex,
    'tWatchMs': tWatchMs,
    'wrist': wrist.name,
    'type': type,
    'speedMs': speedMs,
    'peakG': peakG,
    'clipped': clipped,
    'peakGyroDps': peakGyroDps,
    'durationMs': durationMs,
    'speedOutlier': speedOutlier,
  };
}

abstract interface class PunchSource {
  Stream<PunchEvent> get punches;
  Future<void> start(SessionConfig config);
  Future<void> stop();
  bool get connected;
}

/// Stages mirrored from the watch during a guard calibration.
enum CalibrationPhase {
  guard,
  extension,
  saving,
  complete,
  cancelled,
  failed,
  paused;

  bool get active => switch (this) {
    guard || extension || saving || paused => true,
    complete || cancelled || failed => false,
  };
}

class CalibrationUpdate {
  const CalibrationUpdate({
    required this.id,
    required this.revision,
    required this.wrist,
    required this.phase,
    required this.progress,
    this.holdMs = 3000,
    this.message,
  });

  factory CalibrationUpdate.fromJson(Map<String, dynamic> json) {
    if (json['v'] != 1) {
      throw const FormatException('Unsupported calibration update');
    }
    final progress = (json['progress'] as num).toDouble();
    final holdMs = json['holdMs'] as int;
    final id = json['id'] as int;
    final revision = json['revision'] as int;
    if (!progress.isFinite ||
        progress < 0 ||
        progress > 1 ||
        holdMs <= 0 ||
        id <= 0 ||
        revision < 0) {
      throw const FormatException('Invalid calibration update');
    }
    return CalibrationUpdate(
      id: id,
      revision: revision,
      wrist: Wrist.values.byName(json['wrist'] as String),
      phase: CalibrationPhase.values.byName(json['phase'] as String),
      progress: progress,
      holdMs: holdMs,
      message: json['message'] as String?,
    );
  }

  final int id, revision, holdMs;
  final Wrist wrist;
  final CalibrationPhase phase;
  final double progress;
  final String? message;

  int get secondsRemaining => ((1 - progress) * holdMs / 1000).ceil();

  bool isOlderThan(CalibrationUpdate other) =>
      id < other.id || (id == other.id && revision < other.revision);

  Map<String, Object> toJson() => {
    'v': 1,
    'id': id,
    'revision': revision,
    'wrist': wrist.name,
    'phase': phase.name,
    'progress': progress,
    'holdMs': holdMs,
    if (message != null) 'message': message!,
  };
}

enum PracticePhase {
  active,
  paused,
  complete;

  bool get running => this != complete;
}

/// Watch-authoritative practice view. Punch events are still saved separately
/// and deduplicated by source/session/timestamp.
class PracticeUpdate {
  const PracticeUpdate({
    required this.id,
    required this.revision,
    required this.wrist,
    required this.phase,
    required this.count,
    required this.elapsedSec,
    required this.inGuard,
    this.lastType,
    this.lastSpeedMs,
    this.clipped = false,
  });

  factory PracticeUpdate.fromJson(Map<String, dynamic> json) {
    if (json['v'] != 1) {
      throw const FormatException('Unsupported practice update');
    }
    final value = PracticeUpdate(
      id: json['id'] as int,
      revision: json['revision'] as int,
      wrist: Wrist.values.byName(json['wrist'] as String),
      phase: PracticePhase.values.byName(json['phase'] as String),
      count: json['count'] as int,
      elapsedSec: json['elapsedSec'] as int,
      inGuard: json['inGuard'] as bool,
      lastType: json['lastType'] as String?,
      lastSpeedMs: (json['lastSpeedMs'] as num?)?.toDouble(),
      clipped: json['clipped'] == true,
    );
    if (value.id <= 0 ||
        value.revision < 0 ||
        value.count < 0 ||
        value.elapsedSec < 0 ||
        value.lastSpeedMs?.isFinite == false) {
      throw const FormatException('Invalid practice update');
    }
    return value;
  }

  final int id, revision, count, elapsedSec;
  final Wrist wrist;
  final PracticePhase phase;
  final bool inGuard, clipped;
  final String? lastType;
  final double? lastSpeedMs;

  bool isOlderThan(PracticeUpdate other) =>
      id < other.id || (id == other.id && revision < other.revision);

  Map<String, Object> toJson() => {
    'v': 1,
    'id': id,
    'revision': revision,
    'wrist': wrist.name,
    'phase': phase.name,
    'count': count,
    'elapsedSec': elapsedSec,
    'inGuard': inGuard,
    'clipped': clipped,
    if (lastType != null) 'lastType': lastType!,
    if (lastSpeedMs != null) 'lastSpeedMs': lastSpeedMs!,
  };
}
