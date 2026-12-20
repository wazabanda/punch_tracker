import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:punch_core/punch_core.dart';

import 'wear_source.dart';
import 'training.dart';
import 'progress_screen.dart';
import 'calibration_mirror.dart';
import 'practice_mirror.dart';

const ink = Color(0xFF141712);
const surface = Color(0xFF20241E);
const accent = Color(0xFFCAFA55);
const secondary = Color(0xFFAEB6A8);

void main() => runApp(const PunchTracker());

class PunchTracker extends StatelessWidget {
  const PunchTracker({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Punch Tracker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: ink,
        colorScheme: const ColorScheme.dark(
          primary: accent,
          onPrimary: ink,
          surface: surface,
        ),
        fontFamily: 'Roboto',
        useMaterial3: true,
        textTheme: const TextTheme(bodyMedium: TextStyle(color: secondary)),
      ),
      home: const CompanionScreen(),
    );
  }
}

class CompanionScreen extends StatefulWidget {
  const CompanionScreen({super.key});
  @override
  State<CompanionScreen> createState() => _CompanionScreenState();
}

class _CompanionScreenState extends State<CompanionScreen> {
  late final WearOsPunchSource source;
  int page = 0;
  DetectorConfig detectorConfig = const DetectorConfig();

  @override
  void initState() {
    super.initState();
    source = WearOsPunchSource();
  }

  @override
  void dispose() {
    source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: source,
      builder: (context, _) {
        final practice = source.practice;
        final latestCalibration = source.calibration;
        final calibration =
            latestCalibration != null &&
                (practice == null || latestCalibration.id > practice.id)
            ? latestCalibration
            : null;
        return Scaffold(
          appBar: AppBar(
            backgroundColor: ink,
            title: const Text(
              'PUNCH TRACKER',
              style: TextStyle(
                fontSize: 15,
                letterSpacing: 2,
                fontWeight: FontWeight.w800,
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 20),
                child: Icon(
                  Icons.watch,
                  color: source.connected ? accent : secondary,
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: calibration != null
                ? CalibrationMirror(
                    update: calibration,
                    fresh: source.calibrationFresh,
                    onDismiss: source.dismissCalibration,
                    onReconnect: () => source.refresh(ping: true),
                  )
                : practice != null
                ? PracticeMirror(
                    update: practice,
                    fresh: source.practiceFresh,
                    onDismiss: source.dismissPractice,
                    onReconnect: () => source.refresh(ping: true),
                  )
                : RefreshIndicator(
                    onRefresh: () => source.refresh(ping: true),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                      key: PageStorageKey(page),
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: switch (page) {
                        0 => _home(),
                        1 => [
                          ProgressPanel(
                            entries: source.history,
                            loading: source.historyLoading,
                          ),
                        ],
                        _ => _debug(),
                      },
                    ),
                  ),
          ),
          bottomNavigationBar: calibration != null || practice != null
              ? null
              : NavigationBar(
                  selectedIndex: page,
                  onDestinationSelected: (value) =>
                      setState(() => page = value),
                  backgroundColor: surface,
                  indicatorColor: accent,
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.sports_mma_outlined),
                      selectedIcon: Icon(Icons.sports_mma, color: ink),
                      label: 'Counter',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.bar_chart_outlined),
                      selectedIcon: Icon(Icons.bar_chart, color: ink),
                      label: 'Progress',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.monitor_heart_outlined),
                      selectedIcon: Icon(Icons.monitor_heart, color: ink),
                      label: 'Debug',
                    ),
                  ],
                ),
        );
      },
    );
  }

  List<Widget> _home() {
    final today = TrainingStats(source.history, now: DateTime.now(), days: 1);
    final latest = latestDetected(source.history);
    final practice = latest == null
        ? <TrainingEntry>[]
        : source.history
              .where((entry) => entry.sessionKey == latest.sessionKey)
              .toList();
    final average = meanSpeed(practice);
    return [
      const Text(
        'Punch counter',
        style: TextStyle(
          fontSize: 34,
          height: 1.1,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        MaterialLocalizations.of(context).formatFullDate(DateTime.now()),
        style: const TextStyle(color: secondary),
      ),
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: accent.withValues(alpha: .3)),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.circle,
                  color: source.connected ? accent : secondary,
                  size: 8,
                ),
                const SizedBox(width: 6),
                Text(
                  source.connected ? 'Watch connected' : 'Watch unavailable',
                  style: TextStyle(
                    color: source.connected ? accent : secondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Semantics(
              label: 'Total punches today',
              value: source.historyLoading ? 'Loading' : '${today.count}',
              child: Text(
                source.historyLoading ? '—' : '${today.count}',
                style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 88,
                  height: 1.1,
                  color: accent,
                ),
              ),
            ),
            const Text(
              'PUNCHES TODAY',
              style: TextStyle(
                fontSize: 12,
                letterSpacing: 1.6,
                color: secondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _countDetail('${today.detectedCount}', 'Detected'),
                Container(height: 40, width: 1, color: Colors.white12),
                _countDetail('${today.manualCount}', 'Manual'),
              ],
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: source.manualBusy || source.historyLoading
                        ? null
                        : source.addManual,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                    ),
                    icon: const Icon(Icons.add, size: 26),
                    label: const Text(
                      'Add punch',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                IconButton.outlined(
                  tooltip: 'Undo last manual punch',
                  onPressed:
                      source.manualBusy || source.latestManualToday == null
                      ? null
                      : source.undoManual,
                  style: IconButton.styleFrom(minimumSize: const Size(56, 56)),
                  icon: const Icon(Icons.remove),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Watch punches count automatically. Use + to log manually.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: secondary),
            ),
          ],
        ),
      ),
      if (source.historyError != null) ...[
        const SizedBox(height: 8),
        Text(
          source.historyError!,
          style: const TextStyle(color: Colors.orangeAccent),
        ),
      ],
      const SizedBox(height: 20),
      _heading('Latest watch practice'),
      const SizedBox(height: 10),
      if (latest != null) ...[
        Row(
          children: [
            Expanded(
              child: _metric('PUNCHES', '${practice.length}', 'this practice'),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _metric(
                'AVG SPEED',
                average?.toStringAsFixed(1) ?? '—',
                'm/s estimated',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _empty(
          latest.punch!.type,
          'Last punch · ${latest.punch!.speedMs.toStringAsFixed(1)} m/s${latest.punch!.speedOutlier ? ' (outlier)' : ''}',
        ),
      ] else
        _empty(
          'Ready to count',
          'Open Practice on your watch, calibrate your guard, and tap Start.',
        ),
      const SizedBox(height: 20),
      OutlinedButton.icon(
        onPressed: () => setState(() => page = 1),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        icon: const Icon(Icons.bar_chart),
        label: const Text('View progress'),
      ),
      const SizedBox(height: 20),
      _connectionCard(),
    ];
  }

  Widget _countDetail(String value, String label) => Column(
    children: [
      Text(
        value,
        style: const TextStyle(
          fontSize: 23,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
      Text(label, style: const TextStyle(fontSize: 12, color: secondary)),
    ],
  );

  List<Widget> _debug() => [
    const Text(
      'Watch diagnostics',
      style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
    ),
    const SizedBox(height: 20),
    _connectionCard(),
    if (source.error != null) ...[
      const SizedBox(height: 10),
      Text(source.error!, style: const TextStyle(color: Colors.orangeAccent)),
    ],
    const SizedBox(height: 20),
    _heading('Live sensors'),
    const SizedBox(height: 10),
    Row(
      children: [
        Expanded(child: _metric('ACCELEROMETER', _value('sampleHz'), 'Hz')),
        const SizedBox(width: 12),
        Expanded(child: _metric('GYROSCOPE', _value('gyroHz'), 'Hz')),
      ],
    ),
    const SizedBox(height: 12),
    Row(
      children: [
        Expanded(
          child: _metric(
            'ACCEL RANGE',
            _value('maxRangeG', decimals: 1),
            '± g',
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: _metric('BATTERY', _value('battery'), '%')),
      ],
    ),
    const SizedBox(height: 20),
    _heading('Live punches'),
    const SizedBox(height: 8),
    if (source.lastPunch case final punch?)
      _empty(
        punch.type,
        '${punch.speedMs.toStringAsFixed(1)} m/s${punch.speedOutlier ? '*' : ''} · ${source.punchCount} events${punch.clipped ? '\nPeak g may be clipped' : ''}',
      )
    else
      _empty(
        'Waiting for punch events',
        source.status['detectorReady'] == true
            ? 'Open Practice on your watch and start punching.'
            : 'Open Practice on the watch and calibrate your guard.',
      ),
    const SizedBox(height: 16),
    Card(
      color: surface,
      child: ListTile(
        leading: const Icon(Icons.tune, color: accent),
        title: const Text('Detector tuning'),
        subtitle: Text(
          'Trigger ${detectorConfig.triggerG.toStringAsFixed(1)} g · ${detectorConfig.guardAngleDeg.toStringAsFixed(0)}° guard',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: _openTuning,
      ),
    ),
    const SizedBox(height: 24),
    Row(
      children: [
        Expanded(child: _heading('Recordings')),
        TextButton.icon(
          onPressed: source.selected == null ? null : source.requestRecordings,
          icon: const Icon(Icons.sync, size: 18),
          label: const Text('Sync'),
        ),
      ],
    ),
    if (source.recordings.isEmpty)
      _empty(
        'No files received',
        'Save a recording on your watch. It will sync automatically.',
      ),
    for (final recording in source.recordings) _recording(recording),
    const SizedBox(height: 24),
    _heading('Event log'),
    const SizedBox(height: 8),
    if (source.events.isEmpty)
      _empty(
        'Waiting for activity',
        'Connection and transfer events appear here.',
      ),
    for (final event in source.events)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              TimeOfDay.fromDateTime(event.at).format(context),
              style: const TextStyle(color: secondary, fontSize: 12),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                event.text,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
  ];

  Future<void> _openTuning() async {
    final config = await Navigator.of(context).push<DetectorConfig>(
      MaterialPageRoute(
        builder: (_) => DetectorTuningScreen(config: detectorConfig),
      ),
    );
    if (config != null && mounted) {
      setState(() => detectorConfig = config);
      await source.updateConfig(config);
    }
  }

  String _value(String key, {int decimals = 0}) {
    final value = source.status[key];
    return source.connected && value is num
        ? value.toStringAsFixed(decimals)
        : '—';
  }

  Widget _connectionCard() => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: surface,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(
        color: source.connected
            ? accent.withValues(alpha: .35)
            : Colors.white12,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: ink,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                Icons.watch_outlined,
                size: 32,
                color: source.connected ? accent : secondary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    source.selected?.name ?? 'Wear OS watch',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    source.connected
                        ? '● Connected'
                        : source.selected != null
                        ? 'Waiting for watch app'
                        : '● Disconnected',
                    style: TextStyle(
                      color: source.connected ? accent : secondary,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Refresh connection',
              onPressed: source.refreshing
                  ? null
                  : () => source.refresh(ping: true),
              icon: source.refreshing
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
            ),
          ],
        ),
        if (source.nodes.length > 1)
          DropdownButton<String>(
            isExpanded: true,
            value: source.selectedId,
            items: source.nodes
                .map(
                  (node) =>
                      DropdownMenuItem(value: node.id, child: Text(node.name)),
                )
                .toList(),
            onChanged: (id) {
              if (id != null) source.select(id);
            },
          ),
        const SizedBox(height: 14),
        Text(
          source.connected
              ? source.status['watchAppAwake'] == false
                    ? 'Watch is connected. Open Debug on the watch to see live sensor rates.'
                    : 'Watch app responding over Wear OS Data Layer.'
              : 'Pair the watch with this phone and open Punch Tracker on the watch.',
        ),
      ],
    ),
  );

  Widget _metric(String label, String value, String unit) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: surface,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10,
            letterSpacing: .8,
            fontWeight: FontWeight.bold,
            color: secondary,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          value,
          style: const TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.w800,
            color: accent,
            height: 1,
          ),
        ),
        const SizedBox(height: 6),
        Text(unit, style: const TextStyle(fontSize: 12)),
      ],
    ),
  );

  Widget _heading(String label) => Text(
    label,
    style: const TextStyle(
      color: Colors.white,
      fontSize: 20,
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _empty(String title, String subtitle) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: surface,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
        ),
        const SizedBox(height: 5),
        Text(subtitle),
      ],
    ),
  );

  Widget _recording(Recording recording) => Card(
    color: surface,
    margin: const EdgeInsets.only(bottom: 10),
    child: ListTile(
      leading: const Icon(Icons.description_outlined, color: accent),
      title: Text(
        recording.label,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        '${recording.wrist} · ${recording.hz.toStringAsFixed(0)} Hz · ${recording.rows} rows${recording.clipped > 0 ? '\n${recording.clipped} possible clipped samples' : ''}',
      ),
      trailing: IconButton(
        tooltip: 'Share CSV and metadata',
        icon: const Icon(Icons.ios_share),
        onPressed: () async {
          await Share.shareXFiles([
            XFile(recording.path),
            XFile(recording.metadataPath),
          ], subject: recording.label);
        },
      ),
    ),
  );
}

class DetectorTuningScreen extends StatefulWidget {
  const DetectorTuningScreen({super.key, required this.config});
  final DetectorConfig config;
  @override
  State<DetectorTuningScreen> createState() => _DetectorTuningScreenState();
}

class _DetectorTuningScreenState extends State<DetectorTuningScreen> {
  late Map<String, Object> values = widget.config.toJson();

  Widget _slider(
    String key,
    String title,
    double min,
    double max,
    int divisions,
    String suffix, {
    bool integer = false,
  }) {
    final value = (values[key] as num).toDouble().clamp(min, max);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: const TextStyle(color: Colors.white)),
              Text(
                '${value.toStringAsFixed(integer ? 0 : 1)} $suffix',
                style: const TextStyle(color: accent),
              ),
            ],
          ),
          Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: (v) =>
                setState(() => values[key] = integer ? v.round() : v),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Detector tuning')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Adjust the motion thresholds, then send them to the watch.',
        ),
        _slider('triggerG', 'Punch trigger', 1, 6, 50, 'g'),
        _slider('guardAngleDeg', 'Guard angle', 10, 60, 50, '°'),
        _slider('guardHoldMs', 'Guard hold', 100, 700, 12, 'ms', integer: true),
        _slider('windowMs', 'Punch window', 200, 700, 20, 'ms', integer: true),
        _slider(
          'refractoryMs',
          'Refractory period',
          100,
          500,
          16,
          'ms',
          integer: true,
        ),
        _slider('hookRotationRatio', 'Hook rotation threshold', .3, 3, 27, ''),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Allow combinations'),
          value: values['allowCombinations'] as bool,
          onChanged: (v) => setState(() => values['allowCombinations'] = v),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(DetectorConfig.fromJson(values)),
          child: const Text('Apply to watch'),
        ),
        TextButton(
          onPressed: () =>
              setState(() => values = const DetectorConfig().toJson()),
          child: const Text('Restore defaults'),
        ),
      ],
    ),
  );
}
