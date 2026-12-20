part of 'main.dart';

const _detectionChannel = MethodChannel('punch_tracker/detection');
const _sampleChannel = EventChannel('punch_tracker/samples');

enum _PracticePhase { setup, calibrate, active }

class DetectionScreen extends StatefulWidget {
  const DetectionScreen({super.key});

  @override
  State<DetectionScreen> createState() => _DetectionScreenState();
}

class _DetectionScreenState extends State<DetectionScreen>
    with WidgetsBindingObserver {
  final _calibrations = <Wrist, GuardCalibration>{};
  _PracticePhase _phase = _PracticePhase.setup;
  Wrist _wrist = Wrist.left;
  Stance _stance = Stance.orthodox;
  DetectorConfig _config = const DetectorConfig();
  DetectorConfig? _pendingConfig;
  GuardCalibrator? _calibrator;
  PunchDetector? _detector;
  StreamSubscription<dynamic>? _samples;
  String? _error;
  bool _loading = true;
  bool _saving = false;
  int _count = 0;
  DetectedPunch? _last;
  double? _startedMs;
  int _elapsed = 0;
  String _sessionId = '';
  bool _inGuard = false;
  int _calibrationId = 0;
  int _calibrationRevision = 0;
  CalibrationPhase? _lastCalibrationPhase;
  double _lastCalibrationProgress = -1;
  bool _calibrationPaused = false;
  int _practiceId = 0;
  int _practiceRevision = 0;
  int _elapsedOffset = 0;
  bool _practicePaused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _detectionChannel.setMethodCallHandler(_onConfig);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data = await _detectionChannel.invokeMapMethod<String, dynamic>(
        'load',
      );
      if (!mounted) return;
      if (data != null) {
        for (final wrist in Wrist.values) {
          final encoded = data[wrist.name];
          if (encoded is String) {
            try {
              final value = GuardCalibration.fromJson(
                jsonDecode(encoded) as Map<String, dynamic>,
              );
              if (value.wrist == wrist) _calibrations[wrist] = value;
            } on FormatException {
              // Recalibrate if a stored calibration is invalid.
            }
          }
        }
        final encoded = data['config'];
        if (encoded is String) {
          _config = DetectorConfig.fromJson(
            jsonDecode(encoded) as Map<String, dynamic>,
          );
        }
      }
    } catch (e) {
      if (mounted) _error = 'Could not load settings: $e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _onConfig(MethodCall call) async {
    if (call.method != 'config' || !mounted) return;
    try {
      final config = DetectorConfig.fromJson(
        jsonDecode(call.arguments as String) as Map<String, dynamic>,
      );
      await _detectionChannel.invokeMethod<void>('saveConfig', {
        'json': jsonEncode(config.toJson()),
      });
      if (!mounted) return;
      setState(() {
        _config = config;
        if (_phase == _PracticePhase.active) _pendingConfig = config;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Invalid detector config: $e');
    }
  }

  void _startCalibration() {
    setState(() {
      _phase = _PracticePhase.calibrate;
      _calibrator = GuardCalibrator(_wrist);
      _error = null;
      _calibrationId = DateTime.now().microsecondsSinceEpoch;
      _calibrationRevision = 0;
      _lastCalibrationPhase = null;
      _lastCalibrationProgress = -1;
      _calibrationPaused = false;
    });
    _mirrorCalibration(CalibrationPhase.guard, 0, force: true);
    _listen();
  }

  void _startPractice() {
    final calibration = _calibrations[_wrist];
    if (calibration == null) return;
    setState(() {
      _phase = _PracticePhase.active;
      _detector = PunchDetector(
        calibration: calibration,
        stance: _stance,
        config: _config,
      );
      _count = 0;
      _last = null;
      _startedMs = null;
      _elapsed = 0;
      _inGuard = false;
      _pendingConfig = null;
      _error = null;
      _practiceId = DateTime.now().microsecondsSinceEpoch;
      _sessionId = 'practice-$_practiceId';
      _practiceRevision = 0;
      _elapsedOffset = 0;
      _practicePaused = false;
    });
    _reportState();
    _mirrorPractice(PracticePhase.active);
    _listen();
  }

  void _listen() {
    _samples = _sampleChannel.receiveBroadcastStream().listen(
      _onSamples,
      onError: (Object error) {
        if (!mounted) return;
        final message = 'Sensor error: $error';
        setState(() => _error = message);
        if (_phase == _PracticePhase.calibrate) {
          _mirrorCalibration(
            CalibrationPhase.failed,
            0,
            message: message,
            force: true,
          );
          unawaited(_stop(calibrationFinished: true));
        }
      },
    );
  }

  void _onSamples(dynamic batch) {
    if (!mounted ||
        _phase == _PracticePhase.setup ||
        (_phase == _PracticePhase.calibrate && _calibrationPaused) ||
        (_phase == _PracticePhase.active && _practicePaused)) {
      return;
    }
    final oldCount = _count;
    final oldElapsed = _elapsed;
    final oldGuard = _inGuard;
    for (final values in batch as List) {
      final row = values as List;
      final sample = SensorSample(
        tMs: (row[0] as num).toDouble(),
        acceleration: Vec3.fromList(row.sublist(1, 4)),
        gyroscope: Vec3.fromList(row.sublist(4, 7)),
        maxRangeG: (row[7] as num).toDouble(),
        clipped: row[8] == 1,
      );
      if (_phase == _PracticePhase.calibrate) {
        final calibrator = _calibrator!;
        calibrator.add(sample);
        if (calibrator.result case final calibration?) {
          if (!_saving) unawaited(_saveCalibration(calibration));
          break;
        }
        _mirrorCalibration(
          calibrator.stage == CalibrationStage.guard
              ? CalibrationPhase.guard
              : CalibrationPhase.extension,
          calibrator.progress,
        );
      } else {
        var detector = _detector!;
        if (_pendingConfig != null &&
            detector.state != DetectorState.punching) {
          detector = PunchDetector(
            calibration: detector.calibration,
            stance: _stance,
            config: _pendingConfig!,
          );
          _detector = detector;
          _pendingConfig = null;
        }
        _startedMs ??= sample.tMs;
        _elapsed = _elapsedOffset + ((sample.tMs - _startedMs!) / 1000).floor();
        final punch = detector.add(sample);
        if (_inGuard != detector.inGuard) {
          _inGuard = detector.inGuard;
          _reportState();
        }
        if (punch != null) {
          _count++;
          _last = punch;
          _sendPunch(punch);
        }
      }
    }
    if (_phase == _PracticePhase.active &&
        (oldCount != _count ||
            oldElapsed != _elapsed ||
            oldGuard != _inGuard)) {
      _mirrorPractice(PracticePhase.active);
    }
    if (mounted &&
        (_phase == _PracticePhase.calibrate ||
            oldCount != _count ||
            oldElapsed != _elapsed ||
            oldGuard != _inGuard)) {
      setState(() {});
    }
  }

  Future<void> _saveCalibration(GuardCalibration calibration) async {
    _saving = true;
    _mirrorCalibration(CalibrationPhase.saving, 1, force: true);
    try {
      await _detectionChannel.invokeMethod<void>('saveCalibration', {
        'json': jsonEncode(calibration.toJson()),
      });
      _mirrorCalibration(CalibrationPhase.complete, 1, force: true);
      if (!mounted) return;
      _calibrations[calibration.wrist] = calibration;
      await _stop(calibrationFinished: true);
    } catch (e) {
      _mirrorCalibration(
        CalibrationPhase.failed,
        0,
        message: 'Could not save guard.',
        force: true,
      );
      if (mounted) {
        setState(() => _error = 'Could not save guard: $e');
        await _stop(calibrationFinished: true);
      }
    } finally {
      _saving = false;
    }
  }

  void _mirrorCalibration(
    CalibrationPhase phase,
    double progress, {
    bool force = false,
    String? message,
  }) {
    // The watch is the source of truth. Send changes in stage immediately and
    // quantize ongoing progress to keep link traffic low.
    if (!force &&
        _lastCalibrationPhase == phase &&
        (progress - _lastCalibrationProgress).abs() < .08 &&
        !(progress == 0 && _lastCalibrationProgress != 0)) {
      return;
    }
    _lastCalibrationPhase = phase;
    _lastCalibrationProgress = progress;
    final update = CalibrationUpdate(
      id: _calibrationId,
      revision: _calibrationRevision++,
      wrist: _wrist,
      phase: phase,
      progress: progress,
      holdMs: _calibrator?.holdMs ?? 3000,
      message: message,
    );
    unawaited(
      _detectionChannel
          .invokeMethod<void>('calibrationState', {
            'json': jsonEncode(update.toJson()),
          })
          .catchError((Object _) {}),
    );
  }

  void _mirrorPractice(PracticePhase phase) {
    final last = _last;
    final update = PracticeUpdate(
      id: _practiceId,
      revision: _practiceRevision++,
      wrist: _wrist,
      phase: phase,
      count: _count,
      elapsedSec: _elapsed,
      inGuard: _inGuard,
      lastType: last?.type,
      lastSpeedMs: last?.features.speedMs,
      clipped: last?.features.clipped ?? false,
    );
    unawaited(
      _detectionChannel
          .invokeMethod<void>('practiceState', {
            'json': jsonEncode(update.toJson()),
          })
          .catchError((Object _) {}),
    );
  }

  void _reportState() {
    unawaited(
      _detectionChannel
          .invokeMethod<void>('state', {
            'detecting': _phase == _PracticePhase.active,
            'inGuard': _inGuard,
          })
          .catchError((Object _) {}),
    );
  }

  void _sendPunch(DetectedPunch punch) {
    final f = punch.features;
    final event = PunchEvent(
      sessionId: _sessionId,
      roundIndex: 0,
      tWatchMs: punch.tMs.round(),
      wrist: _wrist,
      type: punch.type,
      speedMs: f.speedMs,
      peakG: f.peakG,
      clipped: f.clipped,
      peakGyroDps: f.peakGyroDps,
      durationMs: f.durationMs.toDouble(),
      sourceId: 'wearos',
      speedOutlier: f.speedOutlier,
    );
    unawaited(
      _detectionChannel
          .invokeMethod<void>('punch', {'json': jsonEncode(event.toJson())})
          .catchError((Object e) {
            if (mounted) setState(() => _error = 'Punch sync: $e');
          }),
    );
  }

  Future<void> _stop({bool calibrationFinished = false}) async {
    if (_phase == _PracticePhase.calibrate &&
        !calibrationFinished &&
        !_saving) {
      _mirrorCalibration(CalibrationPhase.cancelled, 0, force: true);
    }
    if (_phase == _PracticePhase.active) {
      _inGuard = false;
      _mirrorPractice(PracticePhase.complete);
    }
    final subscription = _samples;
    _samples = null;
    _inGuard = false;
    if (mounted) setState(() => _phase = _PracticePhase.setup);
    _reportState();
    await subscription?.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _phase != _PracticePhase.setup) {
      // Do not integrate across an activity pause. Restart with fresh guard.
      _detector?.reset();
      _inGuard = false;
      if (_phase == _PracticePhase.calibrate && !_saving) {
        _calibrationPaused = true;
        _calibrator = GuardCalibrator(_wrist);
        _mirrorCalibration(CalibrationPhase.paused, 0, force: true);
      }
      if (_phase == _PracticePhase.active) {
        _practicePaused = true;
        _elapsedOffset = _elapsed;
        _startedMs = null;
        _mirrorPractice(PracticePhase.paused);
      }
      _reportState();
    } else if (state == AppLifecycleState.resumed &&
        _phase == _PracticePhase.active &&
        _practicePaused) {
      _practicePaused = false;
      _mirrorPractice(PracticePhase.active);
    } else if (state == AppLifecycleState.resumed &&
        _phase == _PracticePhase.calibrate &&
        _calibrationPaused) {
      _calibrationPaused = false;
      _mirrorCalibration(CalibrationPhase.guard, 0, force: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _detectionChannel.setMethodCallHandler(null);
    if (_phase == _PracticePhase.calibrate && !_saving) {
      _mirrorCalibration(CalibrationPhase.cancelled, 0, force: true);
    }
    if (_phase == _PracticePhase.active) {
      _inGuard = false;
      _mirrorPractice(PracticePhase.complete);
    }
    _phase = _PracticePhase.setup;
    _inGuard = false;
    _reportState();
    unawaited(_samples?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final children = switch (_phase) {
      _PracticePhase.setup => _setup(),
      _PracticePhase.calibrate => _calibration(),
      _PracticePhase.active => _active(),
    };
    return Scaffold(
      body: _RoundBody(
        center: true,
        children: [
          ...children,
          if (_error != null)
            Text(
              _error!,
              style: const TextStyle(fontSize: 11, color: Colors.redAccent),
            ),
        ],
      ),
    );
  }

  List<Widget> _setup() {
    final calibrated = _calibrations.containsKey(_wrist);
    return [
      const Text(
        'Practice',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      OutlinedButton(
        onPressed: _loading
            ? null
            : () => setState(() {
                _wrist = _wrist == Wrist.left ? Wrist.right : Wrist.left;
              }),
        child: Text('${_wrist.name} wrist'),
      ),
      OutlinedButton(
        onPressed: _loading
            ? null
            : () => setState(() {
                _stance = _stance == Stance.orthodox
                    ? Stance.southpaw
                    : Stance.orthodox;
              }),
        child: Text(_stance.name),
      ),
      Text(
        calibrated ? 'Guard calibrated' : 'Calibrate guard first',
        style: TextStyle(fontSize: 11, color: calibrated ? _accent : _muted),
      ),
      FilledButton(
        onPressed: _loading
            ? null
            : calibrated
            ? _startPractice
            : _startCalibration,
        child: Text(calibrated ? 'Start' : 'Calibrate'),
      ),
      if (calibrated)
        TextButton(
          onPressed: _startCalibration,
          child: const Text('Recalibrate'),
        ),
      if (_count > 0) Text('Last practice: $_count punches'),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Back'),
      ),
    ];
  }

  List<Widget> _calibration() {
    final calibrator = _calibrator!;
    final hold = calibrator.stage == CalibrationStage.guard;
    return [
      Icon(
        hold ? Icons.shield_outlined : Icons.sports_mma_outlined,
        color: _accent,
        size: 28,
      ),
      const SizedBox(height: 6),
      Text(
        hold ? 'Hold your guard' : 'Throw one straight',
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      Text(
        hold ? 'Keep still for 3 seconds' : 'Extend forward in the air',
        style: const TextStyle(fontSize: 12, color: _muted),
      ),
      const SizedBox(height: 12),
      LinearProgressIndicator(value: calibrator.progress, color: _accent),
      const SizedBox(height: 10),
      TextButton(
        onPressed: _saving ? null : _stop,
        child: const Text('Cancel'),
      ),
    ];
  }

  List<Widget> _active() {
    final last = _last;
    final mins = _elapsed ~/ 60;
    final secs = (_elapsed % 60).toString().padLeft(2, '0');
    return [
      Text(
        '$mins:$secs · ${_wrist.name.toUpperCase()}',
        style: const TextStyle(fontSize: 12, color: _muted),
      ),
      Text(
        '$_count',
        style: const TextStyle(
          fontSize: 48,
          fontWeight: FontWeight.w800,
          color: _accent,
          height: 1,
        ),
      ),
      const Text('PUNCHES', style: TextStyle(fontSize: 10, letterSpacing: 1.3)),
      const SizedBox(height: 4),
      Text(
        last?.type ?? 'Ready',
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      if (last != null)
        Text(
          '${last.features.speedMs.toStringAsFixed(1)} m/s${last.features.speedOutlier ? '*' : ''}',
          style: const TextStyle(fontSize: 13),
        ),
      if (last?.features.clipped == true)
        const Text(
          'Peak g may be clipped',
          style: TextStyle(fontSize: 10, color: Colors.amberAccent),
        ),
      Text(
        _inGuard ? '● In guard' : '○ Return to guard',
        style: TextStyle(fontSize: 11, color: _inGuard ? _accent : _muted),
      ),
      TextButton(onPressed: _stop, child: const Text('Finish')),
    ];
  }
}
