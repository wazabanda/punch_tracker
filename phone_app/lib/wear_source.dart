import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:punch_core/punch_core.dart';

import 'training.dart';

class WatchNode {
  const WatchNode(this.id, this.name);
  final String id;
  final String name;
}

class Recording {
  Recording(Map<dynamic, dynamic> value)
    : path = value['path'] as String,
      metadataPath = value['metadataPath'] as String,
      metadata =
          jsonDecode(value['metadata'] as String) as Map<String, dynamic>;

  final String path;
  final String metadataPath;
  final Map<String, dynamic> metadata;
  String get label => metadata['label'] as String? ?? 'Recording';
  String get wrist => metadata['wrist'] as String? ?? 'Unknown';
  int get rows => (metadata['rows'] as num?)?.toInt() ?? 0;
  double get hz => (metadata['sampleHz'] as num?)?.toDouble() ?? 0;
  int get clipped => (metadata['clippedAccelSamples'] as num?)?.toInt() ?? 0;
}

class LinkEvent {
  LinkEvent(this.text) : at = DateTime.now();
  final String text;
  final DateTime at;
}

/// Owns the phone's connection, typed punch stream and recording library.
class WearOsPunchSource extends ChangeNotifier implements PunchSource {
  WearOsPunchSource() {
    _channel.setMethodCallHandler(_onMessage);
    unawaited(_loadHistory());
    unawaited(refresh());
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (calibration?.phase.active == true ||
          practice?.phase.running == true) {
        _syncCalibrationWake();
        notifyListeners();
      }
      unawaited(refresh());
    });
  }

  static const _channel = MethodChannel('punch_tracker/wear');
  final _punches = StreamController<PunchEvent>.broadcast();
  final _history = <String, TrainingEntry>{};
  final events = <LinkEvent>[];
  final nodes = <WatchNode>[];
  final statuses = <String, Map<String, dynamic>>{};
  final lastSeen = <String, DateTime>{};
  final _calibrations = <String, CalibrationUpdate>{};
  final _calibrationSeen = <String, DateTime>{};
  final _dismissedCalibrations = <(String, int)>{};
  final _practices = <String, PracticeUpdate>{};
  final _practiceSeen = <String, DateTime>{};
  final _dismissedPractices = <(String, int)>{};
  bool _screenKeptAwake = false;
  List<Recording> recordings = [];
  String? selectedId;
  String? error;
  bool refreshing = false;
  bool _disposed = false;
  Timer? _timer;
  Iterable<TrainingEntry> get history => _history.values;
  PunchEvent? get lastPunch => latestDetected(history)?.punch;
  int get punchCount => history.where((entry) => entry.punch != null).length;
  bool historyLoading = true;
  bool manualBusy = false;
  String? historyError;

  String? get _calibrationNode {
    if (selectedId != null) return selectedId;
    return _calibrations.keys.firstOrNull;
  }

  CalibrationUpdate? get calibration {
    final node = _calibrationNode;
    final value = _calibrations[node];
    if (node == null ||
        value == null ||
        _dismissedCalibrations.contains((node, value.id))) {
      return null;
    }
    return value;
  }

  bool get calibrationFresh {
    final seen = _calibrationSeen[_calibrationNode];
    return seen != null &&
        DateTime.now().difference(seen) < const Duration(seconds: 7);
  }

  void dismissCalibration() {
    final node = _calibrationNode;
    final value = calibration;
    if (node == null || value == null) return;
    _dismissedCalibrations.add((node, value.id));
    _syncCalibrationWake();
    notifyListeners();
  }

  void _receiveCalibration(
    String node,
    Map<String, dynamic> payload, {
    required bool direct,
  }) {
    final update = CalibrationUpdate.fromJson(payload);
    if ((_practices[node]?.id ?? 0) > update.id) return;
    final previous = _calibrations[node];
    if (previous != null && update.isOlderThan(previous)) return;
    // Avoid auto-opening a stale completion snapshot after a new app launch.
    if (!update.phase.active && !direct && previous?.id != update.id) return;
    _calibrations[node] = update;
    final practice = _practices[node];
    if (update.phase.active && practice != null && update.id > practice.id) {
      _dismissedPractices.add((node, practice.id));
    }
    _calibrationSeen[node] = DateTime.now();
    lastSeen[node] = DateTime.now();
    _syncCalibrationWake();
  }

  String? get _practiceNode => selectedId ?? _practices.keys.firstOrNull;

  PracticeUpdate? get practice {
    final node = _practiceNode;
    final value = _practices[node];
    if (node == null ||
        value == null ||
        _dismissedPractices.contains((node, value.id))) {
      return null;
    }
    return value;
  }

  bool get practiceFresh {
    final seen = _practiceSeen[_practiceNode];
    return seen != null &&
        DateTime.now().difference(seen) < const Duration(seconds: 7);
  }

  void dismissPractice() {
    final node = _practiceNode;
    final value = practice;
    if (node == null || value == null) return;
    _dismissedPractices.add((node, value.id));
    _syncCalibrationWake();
    notifyListeners();
  }

  void _receivePractice(
    String node,
    Map<String, dynamic> payload, {
    required bool direct,
  }) {
    final update = PracticeUpdate.fromJson(payload);
    if ((_calibrations[node]?.id ?? 0) > update.id) return;
    final previous = _practices[node];
    if (previous != null && update.isOlderThan(previous)) return;
    if (!update.phase.running && !direct && previous?.id != update.id) return;
    _practices[node] = update;
    _practiceSeen[node] = DateTime.now();
    lastSeen[node] = DateTime.now();
    final calibration = _calibrations[node];
    if (update.phase.running &&
        calibration != null &&
        update.id > calibration.id) {
      _dismissedCalibrations.add((node, calibration.id));
    }
    _syncCalibrationWake();
  }

  void _syncCalibrationWake() {
    final enabled =
        (calibration?.phase.active == true && calibrationFresh) ||
        (practice?.phase.running == true && practiceFresh);
    if (enabled == _screenKeptAwake) return;
    _screenKeptAwake = enabled;
    unawaited(
      _channel
          .invokeMethod<void>('keepScreenOn', {'enabled': enabled})
          .catchError((Object _) {}),
    );
  }

  Future<void> _loadHistory() async {
    try {
      final items = await _channel.invokeListMethod<dynamic>('history') ?? [];
      if (_disposed) return;
      for (final item in items) {
        try {
          final entry = TrainingEntry.fromStored(item as Map);
          _history[entry.key] = entry;
        } catch (_) {
          // Ignore corrupt or future-version history records.
        }
      }
    } catch (e) {
      historyError = 'Could not load punch history: $e';
    } finally {
      historyLoading = false;
      if (!_disposed) notifyListeners();
    }
  }

  TrainingEntry? get latestManualToday {
    final today = dayOf(DateTime.now());
    TrainingEntry? latest;
    for (final entry in history) {
      if (!entry.manual || dayOf(entry.at.toLocal()) != today) continue;
      if (latest == null || entry.at.isAfter(latest.at)) latest = entry;
    }
    return latest;
  }

  Future<void> addManual() async {
    if (manualBusy || historyLoading || _disposed) return;
    manualBusy = true;
    historyError = null;
    notifyListeners();
    try {
      final value = await _channel.invokeMapMethod<dynamic, dynamic>(
        'addManual',
      );
      if (value == null) throw StateError('No saved count returned');
      final entry = TrainingEntry.fromStored(value);
      _history[entry.key] = entry;
    } catch (e) {
      historyError = 'Could not save manual count: $e';
    } finally {
      manualBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> undoManual() async {
    final entry = latestManualToday;
    if (entry == null || manualBusy || historyLoading || _disposed) return;
    manualBusy = true;
    historyError = null;
    notifyListeners();
    try {
      final removed = await _channel.invokeMethod<bool>('undoManual', {
        'id': entry.manualId,
      });
      if (removed != true) throw StateError('Manual count was not removed');
      _history.remove(entry.key);
    } catch (e) {
      historyError = 'Could not undo manual count: $e';
    } finally {
      manualBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  Stream<PunchEvent> get punches => _punches.stream;

  WatchNode? get selected {
    for (final node in nodes) {
      if (node.id == selectedId) return node;
    }
    return null;
  }

  @override
  bool get connected {
    final last = lastSeen[selectedId];
    return selected != null &&
        last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 12);
  }

  Map<String, dynamic> get status => statuses[selectedId] ?? {};

  void select(String id) {
    selectedId = id;
    _syncCalibrationWake();
    notifyListeners();
  }

  void _log(String text) {
    events.insert(0, LinkEvent(text));
    if (events.length > 60) events.removeLast();
  }

  Future<void> _onMessage(MethodCall call) async {
    if (call.method != 'message' || _disposed) return;
    try {
      final args = Map<String, dynamic>.from(call.arguments as Map);
      final node = args['node'] as String;
      final path = args['path'] as String;
      final payload =
          jsonDecode(args['payload'] as String) as Map<String, dynamic>;
      if (payload['v'] != 1) {
        _log('Unsupported message version · $path');
      } else if (path == WearPath.status) {
        final wasSeen = lastSeen.containsKey(node);
        lastSeen[node] = DateTime.now();
        statuses[node] = payload;
        if (!wasSeen) _log('Watch status received');
        final calibrationPayload = payload['calibration'];
        if (calibrationPayload is Map) {
          _receiveCalibration(
            node,
            Map<String, dynamic>.from(calibrationPayload),
            direct: false,
          );
        }
        final practicePayload = payload['practice'];
        if (practicePayload is Map) {
          _receivePractice(
            node,
            Map<String, dynamic>.from(practicePayload),
            direct: false,
          );
        }
      } else if (path == WearPath.calibrationStatus) {
        _receiveCalibration(node, payload, direct: true);
      } else if (path == WearPath.practiceStatus) {
        _receivePractice(node, payload, direct: true);
      } else if (path == WearPath.punch) {
        final punch = PunchEvent.fromJson(payload, node);
        final stored = await _channel.invokeMethod<bool>('storePunch', {
          'node': node,
          'payload': jsonEncode(payload),
        });
        if (_disposed) return;
        final eventTime = payload['occurredAtMs'] as num?;
        final entry = TrainingEntry.detected(
          punch,
          receivedAt: DateTime.now(),
          occurredAt: eventTime == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(eventTime.toInt()),
        );
        if (stored == true && !_history.containsKey(entry.key)) {
          _history[entry.key] = entry;
          _punches.add(punch);
          _log('${punch.type} · ${punch.speedMs.toStringAsFixed(1)} m/s');
        }
        await _send(node, WearPath.punchAck, {
          'v': 1,
          'sessionId': punch.sessionId,
          'tWatchMs': punch.tWatchMs,
        });
      } else {
        _log('Received $path');
      }
    } catch (e) {
      _log('Invalid watch message: $e');
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh({bool ping = false}) async {
    if (refreshing || _disposed) return;
    refreshing = true;
    notifyListeners();
    try {
      final values = await _channel.invokeListMethod<dynamic>('nodes') ?? [];
      final found = values
          .map(
            (value) =>
                WatchNode(value['id'] as String, value['name'] as String),
          )
          .toList();
      if (found.map((n) => n.id).join() != nodes.map((n) => n.id).join()) {
        _log(
          found.isEmpty
              ? 'No reachable watch'
              : '${found.length} reachable watch${found.length == 1 ? '' : 'es'}',
        );
      }
      nodes
        ..clear()
        ..addAll(found);
      if (selected == null) selectedId = nodes.firstOrNull?.id;
      _syncCalibrationWake();
      if (ping || !connected || status['watchAppAwake'] == false) {
        for (final node in nodes) {
          await _send(node.id, WearPath.ping, {'v': 1});
        }
      }
      final items =
          await _channel.invokeListMethod<dynamic>('recordings') ?? [];
      final received = items.map((value) => Recording(value as Map)).toList();
      if (received.length > recordings.length) {
        _log('${received.length - recordings.length} new recording(s) saved');
      }
      recordings = received;
      error = null;
    } catch (e) {
      error = e is PlatformException ? e.message ?? e.code : e.toString();
    } finally {
      refreshing = false;
      if (!_disposed) {
        _syncCalibrationWake();
        notifyListeners();
      }
    }
  }

  Future<void> _send(String node, String path, Map<String, Object> body) async {
    await _channel.invokeMethod<void>('send', {
      'node': node,
      'path': path,
      'payload': jsonEncode(body),
    });
  }

  Future<void> requestRecordings() async {
    final node = selected;
    if (node == null) return;
    try {
      await _send(node.id, WearPath.requestRecordings, {'v': 1});
      _log('Requested saved recordings');
      await refresh();
    } catch (e) {
      error = e.toString();
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> updateConfig(DetectorConfig config) async {
    final node = selected;
    if (node == null) return;
    config.validate();
    try {
      await _send(node.id, WearPath.configUpdate, config.toJson());
      _log('Detector config sent to watch');
    } catch (e) {
      error = e.toString();
    }
    if (!_disposed) notifyListeners();
  }

  @override
  Future<void> start(SessionConfig config) async {
    final node = selected;
    if (node == null || !connected || status['detectorReady'] != true) {
      throw StateError('A watch with punch detection must be connected.');
    }
    await _send(node.id, WearPath.sessionStart, config.toJson());
  }

  @override
  Future<void> stop() async {
    final node = selected;
    if (node != null) await _send(node.id, WearPath.sessionStop, {'v': 1});
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (_screenKeptAwake) {
      unawaited(
        _channel
            .invokeMethod<void>('keepScreenOn', {'enabled': false})
            .catchError((Object _) {}),
      );
    }
    _channel.setMethodCallHandler(null);
    unawaited(_punches.close());
    super.dispose();
  }
}

/// ESP32/IMU support is planned after the Wear OS source.
class BleImuPunchSource implements PunchSource {
  @override
  bool get connected => false;
  @override
  Stream<PunchEvent> get punches => const Stream.empty();
  @override
  Future<void> start(SessionConfig config) async =>
      throw UnimplementedError('BLE IMU source');
  @override
  Future<void> stop() async {}
}
