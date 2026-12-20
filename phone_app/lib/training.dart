import 'dart:convert';

import 'package:punch_core/punch_core.dart';

/// A saved watch punch or an explicitly logged manual count. Manual counts
/// have no wrist, speed, or classification measurements.
class TrainingEntry {
  const TrainingEntry({
    required this.key,
    required this.at,
    this.punch,
    this.manualId,
  });

  factory TrainingEntry.fromStored(Map<dynamic, dynamic> stored) {
    final json =
        jsonDecode(stored['payload'] as String) as Map<String, dynamic>;
    if (json['v'] != 1) throw const FormatException('Unknown event version');
    final savedAt = DateTime.fromMillisecondsSinceEpoch(
      (stored['savedAtMs'] as num).toInt(),
    );
    if (json['manual'] == true) {
      final id = json['id'] as String;
      return TrainingEntry(
        key: 'manual:$id',
        at: DateTime.fromMillisecondsSinceEpoch(json['occurredAtMs'] as int),
        manualId: id,
      );
    }
    final punch = PunchEvent.fromJson(json, json['sourceId'] as String);
    final occurredAt = json['occurredAtMs'] as num?;
    return TrainingEntry.detected(
      punch,
      receivedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['receivedAtMs'] as num?)?.toInt() ??
            savedAt.millisecondsSinceEpoch,
      ),
      occurredAt: occurredAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(occurredAt.toInt()),
    );
  }

  factory TrainingEntry.detected(
    PunchEvent punch, {
    required DateTime receivedAt,
    DateTime? occurredAt,
  }) {
    // Older builds encode the practice start time in the session ID. Group
    // those events by the training date even when they sync the next day.
    final match = RegExp(r'^practice-(\d+)$').firstMatch(punch.sessionId);
    final start = match == null ? null : int.tryParse(match.group(1)!);
    final at =
        occurredAt ??
        (start == null
            ? receivedAt
            : DateTime.fromMicrosecondsSinceEpoch(start));
    return TrainingEntry(
      key: '${punch.sourceId}:${punch.sessionId}:${punch.tWatchMs}',
      at: at,
      punch: punch,
    );
  }

  final String key;
  final DateTime at;
  final PunchEvent? punch;
  final String? manualId;

  bool get manual => manualId != null;
  String get type => manual ? 'manual' : punch!.type.toLowerCase();
  double? get speed {
    final p = punch;
    return p == null || p.speedOutlier || !p.speedMs.isFinite || p.speedMs < 0
        ? null
        : p.speedMs;
  }

  String? get sessionKey =>
      punch == null ? null : '${punch!.sourceId}:${punch!.sessionId}';
}

DateTime dayOf(DateTime date) => DateTime(date.year, date.month, date.day);

class DailyTraining {
  const DailyTraining(this.date, this.entries);
  final DateTime date;
  final List<TrainingEntry> entries;
  int get count => entries.length;
  double? get averageSpeed => meanSpeed(entries);
}

double? meanSpeed(Iterable<TrainingEntry> entries) {
  var sum = 0.0;
  var count = 0;
  for (final entry in entries) {
    final speed = entry.speed;
    if (speed == null) continue;
    sum += speed;
    count++;
  }
  return count == 0 ? null : sum / count;
}

class TrainingStats {
  TrainingStats(
    Iterable<TrainingEntry> entries, {
    required DateTime now,
    required int days,
    Wrist? wrist,
  }) : buckets = _daily(entries, now, days, wrist);

  final List<DailyTraining> buckets;

  Iterable<TrainingEntry> get entries => buckets.expand((day) => day.entries);
  int get count => buckets.fold(0, (sum, day) => sum + day.count);
  int get manualCount => entries.where((entry) => entry.manual).length;
  int get detectedCount => count - manualCount;
  int get clippedCount =>
      entries.where((entry) => entry.punch?.clipped == true).length;
  double? get averageSpeed => meanSpeed(entries);
  double? get topSpeed {
    double? maximum;
    for (final entry in entries) {
      final speed = entry.speed;
      if (speed != null && (maximum == null || speed > maximum)) {
        maximum = speed;
      }
    }
    return maximum;
  }

  Map<String, int> get mix {
    final counts = <String, int>{};
    for (final entry in entries) {
      final label = switch (entry.type) {
        'jab' => 'Jabs',
        'cross' => 'Crosses',
        'lead hook' || 'rear hook' || 'hook' => 'Hooks',
        'lead uppercut' || 'rear uppercut' || 'uppercut' => 'Uppercuts',
        'manual' => 'Manual',
        _ => 'Unknown',
      };
      counts.update(label, (value) => value + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  static List<DailyTraining> _daily(
    Iterable<TrainingEntry> entries,
    DateTime now,
    int days,
    Wrist? wrist,
  ) {
    final today = dayOf(now);
    final buckets = {
      for (var i = days - 1; i >= 0; i--)
        DateTime(today.year, today.month, today.day - i): <TrainingEntry>[],
    };
    for (final entry in entries) {
      if (wrist != null && entry.punch?.wrist != wrist) continue;
      buckets[dayOf(entry.at.toLocal())]?.add(entry);
    }
    return [
      for (final bucket in buckets.entries)
        DailyTraining(bucket.key, bucket.value),
    ];
  }
}

TrainingEntry? latestDetected(Iterable<TrainingEntry> entries) {
  TrainingEntry? latest;
  for (final entry in entries) {
    if (entry.punch == null) continue;
    if (latest == null ||
        entry.at.isAfter(latest.at) ||
        (entry.at == latest.at &&
            entry.punch!.tWatchMs > latest.punch!.tWatchMs)) {
      latest = entry;
    }
  }
  return latest;
}
