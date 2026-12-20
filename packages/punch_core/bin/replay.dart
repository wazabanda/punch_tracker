import 'dart:convert';
import 'dart:io';

import 'package:punch_core/punch_core.dart';

/// Replay M1 CSV files using accel rows (and the timestamped latest gyro).
List<SensorSample> readCsv(File file, {double? maxRangeG}) {
  final lines = file
      .readAsLinesSync()
      .where((line) => line.trim().isNotEmpty)
      .toList();
  if (lines.isEmpty) return [];
  final columns = lines.first.trim().split(',').map((s) => s.trim()).toList();
  final samples = <SensorSample>[];
  for (final line in lines.skip(1)) {
    final row = line.split(',');
    String field(String key) {
      final index = columns.indexOf(key);
      return index < 0 || index >= row.length ? '' : row[index].trim();
    }

    if (columns.contains('event') && field('event') != 'accel') continue;
    final values = [
      't_ms',
      'ax',
      'ay',
      'az',
      'gx',
      'gy',
      'gz',
    ].map((key) => double.tryParse(field(key))).toList();
    if (values.any((v) => v == null || !v.isFinite)) continue;
    final gyroTime = double.tryParse(field('gyro_t_ms'));
    if (gyroTime != null && (values[0]! - gyroTime).abs() > 50) continue;
    samples.add(
      SensorSample(
        tMs: values[0]!,
        acceleration: Vec3(values[1]!, values[2]!, values[3]!),
        gyroscope: Vec3(values[4]!, values[5]!, values[6]!),
        maxRangeG: maxRangeG,
        clipped: field('accel_clipped') == '1',
      ),
    );
  }
  samples.sort((a, b) => a.tMs.compareTo(b.tMs));
  return samples;
}

void main(List<String> args) {
  if (args.contains('--help')) {
    print(
      'dart run bin/replay.dart [CSV or directory] [--calibration FILE.json] [--config FILE.json] [--stance orthodox|southpaw]',
    );
    return;
  }
  String? option(String name) {
    final index = args.indexOf(name);
    return index >= 0 && index + 1 < args.length ? args[index + 1] : null;
  }

  final path = args.isNotEmpty && !args.first.startsWith('--')
      ? args.first
      : 'test/fixtures';
  final configPath = option('--config');
  final config = configPath == null
      ? const DetectorConfig()
      : DetectorConfig.fromJson(
          jsonDecode(File(configPath).readAsStringSync())
              as Map<String, dynamic>,
        );
  final calibrationPath = option('--calibration');
  final calibration = calibrationPath == null
      ? null
      : GuardCalibration.fromJson(
          jsonDecode(File(calibrationPath).readAsStringSync())
              as Map<String, dynamic>,
        );
  final stance = Stance.values.byName(option('--stance') ?? 'orthodox');
  final files = Directory(path).existsSync()
      ? Directory(path)
            .listSync()
            .whereType<File>()
            .where((file) => file.path.endsWith('.csv'))
            .toList()
      : [File(path)];
  if (files.isEmpty) print('No CSV fixtures found in $path.');
  for (final file in files) {
    final sidecar = File(file.path.replaceFirst(RegExp(r'\.csv$'), '.json'));
    final meta = sidecar.existsSync()
        ? jsonDecode(sidecar.readAsStringSync()) as Map<String, dynamic>
        : <String, dynamic>{};
    final samples = readCsv(
      file,
      maxRangeG: (meta['maxRangeG'] as num?)?.toDouble(),
    );
    final wrist = Wrist.values.byName(
      meta['wrist'] as String? ?? calibration?.wrist.name ?? 'left',
    );
    if (samples.isEmpty) {
      print('${file.path}: no valid accel/gyro rows');
      continue;
    }
    var learned = calibration;
    if (learned == null) {
      // Labelled files should begin with a 3 second guard hold and a straight
      // extension, or use a separate explicit calibration JSON.
      final calibrator = GuardCalibrator(wrist);
      for (final sample in samples) {
        calibrator.add(sample);
        if (calibrator.result != null) break;
      }
      learned = calibrator.result;
    }
    if (learned == null || learned.wrist != wrist) {
      print(
        '${file.path}: no matching calibration. Supply --calibration FILE.json or record 3 seconds of guard then a straight.',
      );
      continue;
    }
    final detector = PunchDetector(
      calibration: learned,
      stance: stance,
      config: config,
    );
    var count = 0;
    print(
      '${file.path} (${samples.length} samples, ${meta['label'] ?? 'unlabelled'})',
    );
    for (final sample in samples) {
      final punch = detector.add(sample);
      if (punch == null) continue;
      count++;
      print(
        jsonEncode({
          't_ms': punch.tMs,
          'type': punch.type,
          ...punch.features.toJson(),
        }),
      );
    }
    print('$count detected punches');
  }
}
