import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:punch_core/punch_core.dart';

part 'detection_screen.dart';

const _channel = MethodChannel('punch_tracker/recorder');
const _link = MethodChannel('punch_tracker/watch_link');
const _accent = Color(0xFFCAFA55);
const _muted = Color(0xFFB2B8AC);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const PunchTracker());
}

class PunchTracker extends StatelessWidget {
  const PunchTracker({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Punch Tracker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: const ColorScheme.dark(
          primary: _accent,
          onPrimary: Color(0xFF152000),
          surface: Color(0xFF191C18),
        ),
        scaffoldBackgroundColor: Colors.black,
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          ),
        ),
      ),
      home: const IdleScreen(),
    );
  }
}

class IdleScreen extends StatefulWidget {
  const IdleScreen({super.key});

  @override
  State<IdleScreen> createState() => _IdleScreenState();
}

class _IdleScreenState extends State<IdleScreen> {
  bool phoneConnected = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _checkConnection();
    _timer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _checkConnection(),
    );
  }

  Future<void> _checkConnection() async {
    try {
      final status = await _link.invokeMapMethod<String, dynamic>('status');
      if (mounted) {
        setState(
          () => phoneConnected =
              (status?['phones'] as List?)?.isNotEmpty ?? false,
        );
      }
    } on PlatformException {
      if (mounted) setState(() => phoneConnected = false);
    } on MissingPluginException {
      // No Data Layer available on this device.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _RoundBody(
        center: true,
        children: [
          const Icon(Icons.sports_mma_outlined, color: _accent, size: 26),
          const SizedBox(height: 6),
          const Text(
            'Punch Tracker',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'Waiting for session',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: _muted),
          ),
          Text(
            phoneConnected ? 'Phone connected' : 'Phone disconnected',
            style: TextStyle(
              fontSize: 11,
              color: phoneConnected ? _accent : _muted,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const DetectionScreen()),
            ),
            child: const Text('Practice'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const DebugScreen()),
            ),
            child: const Text('Debug'),
          ),
        ],
      ),
    );
  }
}

class DebugScreen extends StatefulWidget {
  const DebugScreen({super.key});

  @override
  State<DebugScreen> createState() => _DebugScreenState();
}

class _DebugScreenState extends State<DebugScreen> {
  static const labels = [
    'Untagged',
    '10 jabs',
    '10 crosses',
    '10 lead hooks',
    '10 rear hooks',
    '10 lead uppercuts',
    '10 rear uppercuts',
    'Guard / idle',
    'Slow arm raise',
    'Combination',
  ];

  Map<String, dynamic> _status = {};
  Wrist _wrist = Wrist.left;
  String _label = labels.first;
  String? _error;
  bool _busy = true;
  Timer? _timer;
  bool _polling = false;

  bool get _recording => _status['recording'] == true;
  bool get _ready => _status['listening'] == true;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    await _command('open');
    if (!mounted) return;
    _timer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _refresh(),
    );
  }

  Future<void> _refresh() async {
    if (_busy || _polling) return;
    _polling = true;
    try {
      final status = await _channel.invokeMapMethod<String, dynamic>('status');
      if (mounted && !_busy && status != null) {
        setState(() => _status = status);
      }
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    } on MissingPluginException {
      if (mounted) setState(() => _error = 'Watch sensor channel unavailable.');
    } finally {
      _polling = false;
    }
  }

  Future<void> _command(String method, [Map<String, String>? arguments]) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final status = await _channel.invokeMapMethod<String, dynamic>(
        method,
        arguments,
      );
      if (mounted && status != null) setState(() => _status = status);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? e.code);
    } on MissingPluginException {
      if (mounted) setState(() => _error = 'Watch sensor channel unavailable.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    // Android also finalizes an open recording when the activity pauses.
    unawaited(_close());
    super.dispose();
  }

  Future<void> _close() async {
    try {
      await _channel.invokeMethod<void>('close');
    } on PlatformException {
      // Native lifecycle cleanup handles an interrupted screen.
    } on MissingPluginException {
      // No sensors were registered.
    }
  }

  String _number(String key, {int decimals = 1}) {
    final value = _status[key];
    return value is num ? value.toStringAsFixed(decimals) : '—';
  }

  String get _elapsed {
    final seconds = (_status['elapsedSec'] as num?)?.toInt() ?? 0;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Future<void> _chooseLabel() async {
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          body: _RoundBody(
            children: [
              const Text('Recording tag', style: TextStyle(fontSize: 16)),
              const SizedBox(height: 8),
              for (final label in labels)
                TextButton(
                  onPressed: () => Navigator.of(context).pop(label),
                  child: Text(label, textAlign: TextAlign.center),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted && value != null) setState(() => _label = value);
  }

  @override
  Widget build(BuildContext context) {
    final error = _error ?? _status['error'] as String?;
    final clips = (_status['clipCount'] as num?) ?? 0;
    final saved = (_status['savedCount'] as num?) ?? 0;
    return Scaffold(
      body: _RoundBody(
        children: [
          Text(
            _recording ? '● RECORDING' : 'Debug / Record',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: _recording ? Colors.redAccent : _muted,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _recording ? _elapsed : '${_number('sampleHz', decimals: 0)} Hz',
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
          ),
          Text(
            _recording
                ? 'Accel ${_number('sampleHz', decimals: 0)} Hz'
                : 'Accelerometer',
            style: const TextStyle(fontSize: 11, color: _muted),
          ),
          Text(
            'Gyro ${_number('gyroHz', decimals: 0)} Hz',
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy || (!_ready && !_recording)
                ? null
                : () => _recording
                      ? _command('stop')
                      : _command('start', {
                          'label': _label,
                          'wrist': _wrist.name,
                        }),
            style: _recording
                ? FilledButton.styleFrom(backgroundColor: Colors.redAccent)
                : null,
            icon: Icon(
              _recording ? Icons.stop : Icons.fiber_manual_record,
              size: 18,
            ),
            label: Text(_recording ? 'Stop & save' : 'Record'),
          ),
          if (!_recording) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _busy ? null : _chooseLabel,
              child: Text(_label, textAlign: TextAlign.center),
            ),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _wrist = _wrist == Wrist.left ? Wrist.right : Wrist.left;
                    }),
              child: Text('Wrist: ${_wrist.name}'),
            ),
          ] else
            Text('$_label · ${_wrist.name}', textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(
            'Accel range ±${_number('maxRangeG')} g',
            textAlign: TextAlign.center,
          ),
          Text(
            'Gyro ±${_number('gyroMaxRangeRadS')} rad/s',
            textAlign: TextAlign.center,
          ),
          if (clips > 0)
            Text(
              '$clips possible clipped accel samples',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.amberAccent, fontSize: 12),
            ),
          if (_recording) Text('${_status['rows'] ?? 0} rows'),
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(
              error,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.redAccent),
            ),
          ],
          const SizedBox(height: 10),
          Text('$saved saved CSV${saved == 1 ? '' : 's'}'),
          if (_status['lastSaved'] != null)
            const Text(
              'Last recording saved',
              textAlign: TextAlign.center,
              style: TextStyle(color: _accent, fontSize: 11),
            ),
          if (!_recording && saved > 0) ...[
            TextButton(
              onPressed: () async {
                try {
                  await _link.invokeMethod<void>('send');
                } on PlatformException catch (e) {
                  if (mounted) setState(() => _error = e.message);
                } on MissingPluginException {
                  if (mounted) {
                    setState(() => _error = 'Phone link unavailable');
                  }
                }
              },
              child: const Text('Send to phone'),
            ),
            if (_status['transfer'] case final String transfer
                when transfer.isNotEmpty)
              Text(
                transfer,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11),
              ),
          ],
          if (!_recording)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Back'),
            ),
        ],
      ),
    );
  }
}

/// The inset keeps controls clear of the circular edges on a Galaxy Watch.
class _RoundBody extends StatelessWidget {
  const _RoundBody({required this.children, this.center = false});

  final List<Widget> children;
  final bool center;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontal = constraints.maxWidth * 0.16;
          const vertical = 24.0;
          return SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: horizontal,
              vertical: vertical,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - vertical * 2).clamp(
                  0.0,
                  double.infinity,
                ),
              ),
              child: Column(
                mainAxisAlignment: center
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children
                    .map(
                      (child) => DefaultTextStyle.merge(
                        textAlign: TextAlign.center,
                        child: child,
                      ),
                    )
                    .toList(),
              ),
            ),
          );
        },
      ),
    );
  }
}
