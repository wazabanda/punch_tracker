import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:punch_core/punch_core.dart';
import 'package:url_launcher/url_launcher.dart';

import 'training.dart';
import 'speed_benchmarks.dart';

const _accent = Color(0xFFCAFA55);
const _panel = Color(0xFF20241E);
const _muted = Color(0xFFAEB6A8);
const _blue = Color(0xFF90C9FF);

class ProgressPanel extends StatefulWidget {
  const ProgressPanel({
    super.key,
    required this.entries,
    required this.loading,
  });

  final Iterable<TrainingEntry> entries;
  final bool loading;

  @override
  State<ProgressPanel> createState() => _ProgressPanelState();
}

class _ProgressPanelState extends State<ProgressPanel> {
  int _days = 7;
  Wrist? _wrist;
  SpeedPunch _speedPunch = SpeedPunch.all;
  int _studyIndex = 0;

  @override
  Widget build(BuildContext context) {
    final stats = TrainingStats(
      widget.entries,
      now: DateTime.now(),
      days: _days,
      wrist: _wrist,
    );
    final countValues = stats.buckets
        .map((day) => day.count.toDouble())
        .toList();
    final speedProgress = SpeedProgress(
      widget.entries,
      now: DateTime.now(),
      days: _days,
      wrist: _wrist,
      punch: _speedPunch,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Progress',
          style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          'Your last $_days days of training.',
          style: const TextStyle(color: _muted),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 7, label: Text('7 days')),
                  ButtonSegment(value: 28, label: Text('28 days')),
                ],
                selected: {_days},
                onSelectionChanged: (value) =>
                    setState(() => _days = value.first),
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  selectedBackgroundColor: _accent,
                  selectedForegroundColor: Colors.black,
                ),
              ),
            ),
            const SizedBox(width: 12),
            DropdownButton<Wrist?>(
              value: _wrist,
              items: const [
                DropdownMenuItem<Wrist?>(
                  value: null,
                  child: Text('All wrists'),
                ),
                DropdownMenuItem(value: Wrist.left, child: Text('Left')),
                DropdownMenuItem(value: Wrist.right, child: Text('Right')),
              ],
              onChanged: (value) => setState(() => _wrist = value),
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (widget.loading)
          const Center(child: CircularProgressIndicator())
        else ...[
          Row(
            children: [
              Expanded(
                child: _summary(
                  'TOTAL PUNCHES',
                  '${stats.count}',
                  '${stats.detectedCount} detected',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _summary(
                  'AVG SPEED',
                  stats.averageSpeed?.toStringAsFixed(1) ?? '—',
                  'm/s estimated',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _chartCard(
            title: 'Punch volume',
            subtitle: 'Punches per day',
            child: _DailyBars(
              days: stats.buckets,
              values: countValues,
              color: _accent,
              integer: true,
            ),
            footer: stats.count == 0
                ? 'No punches logged for this period.'
                : '${stats.manualCount} manual · ${stats.detectedCount} detected',
          ),
          const SizedBox(height: 14),
          _speedCard(speedProgress),
          const SizedBox(height: 14),
          _chartCard(
            title: 'Punch mix',
            subtitle: 'Count by type',
            child: stats.count == 0
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'Your punch types will appear here.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : Column(
                    children: [
                      for (final type in [
                        'Jabs',
                        'Crosses',
                        'Hooks',
                        'Uppercuts',
                        'Unknown',
                        'Manual',
                      ])
                        if (stats.mix.containsKey(type))
                          _MixBar(
                            label: type,
                            count: stats.mix[type]!,
                            total: stats.count,
                          ),
                    ],
                  ),
            footer: _wrist == null
                ? 'Manual counts have no measured type.'
                : 'Filtered to the selected wrist.',
          ),
        ],
      ],
    );
  }

  Widget _speedCard(SpeedProgress progress) {
    final studies = speedStudies(_speedPunch);
    final selected = studies.isEmpty
        ? null
        : studies[_studyIndex.clamp(0, studies.length - 1)];
    final references = selected == null
        ? <CohortSpeed>[]
        : [selected.lower, selected.higher];
    final values = progress.current.buckets
        .map((day) => day.averageSpeed)
        .toList();
    final change = progress.changePercent;
    final mean = progress.current.averageSpeed;
    return _chartCard(
      title: 'Speed over time',
      subtitle: 'Average estimated peak speed · m/s',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<SpeedPunch>(
            key: ValueKey(_speedPunch),
            initialValue: _speedPunch,
            decoration: const InputDecoration(
              labelText: 'Punch type',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final punch in SpeedPunch.values)
                DropdownMenuItem(value: punch, child: Text(punch.label)),
            ],
            onChanged: (value) {
              if (value != null) {
                setState(() {
                  _speedPunch = value;
                  _studyIndex = 0;
                });
              }
            },
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mean == null ? '—' : '${mean.toStringAsFixed(1)} m/s',
                      style: const TextStyle(
                        fontSize: 28,
                        color: _blue,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${progress.samples} measured punches',
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      change == null
                          ? '—'
                          : '${change >= 0 ? '+' : ''}${change.toStringAsFixed(1)}%',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: change == null
                            ? _muted
                            : change >= 0
                            ? _accent
                            : Colors.orangeAccent,
                      ),
                    ),
                    Text(
                      'vs previous $_days days',
                      textAlign: TextAlign.end,
                      style: const TextStyle(color: _muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (mean == null && references.isEmpty)
            const SizedBox(
              height: 148,
              child: Center(
                child: Text(
                  'No measured speeds yet',
                  style: TextStyle(color: _muted),
                ),
              ),
            )
          else
            _DailyBars(
              days: progress.current.buckets,
              values: values,
              color: _blue,
              integer: false,
              references: references,
            ),
          if (mean == null && references.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'No matching measured punches for this period.',
                style: TextStyle(color: _muted, fontSize: 12),
              ),
            ),
          if (selected != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 5,
              children: [
                for (var i = 0; i < references.length; i++)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 16,
                        height: 2,
                        color: i == 0 ? _muted : _accent,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${references[i].label} ${references[i].mean.toStringAsFixed(1)}',
                        style: const TextStyle(fontSize: 11, color: _muted),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 18),
            const Text(
              'Research benchmarks',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 5),
            const Text(
              'Published group averages ± SD, m/s. The selected study appears as dashed lines.',
              style: TextStyle(color: _muted, fontSize: 12),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < studies.length; i++) _studyCard(studies[i], i),
            const SizedBox(height: 8),
            const Text(
              'The studies used different instruments and maximal punch protocols. Your wrist estimate can differ, especially with clipping.',
              style: TextStyle(color: _muted, fontSize: 12),
            ),
          ] else ...[
            const SizedBox(height: 16),
            const Text(
              'Research benchmarks',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Compare published novice, experienced, junior and elite averages for a specific punch.',
              style: TextStyle(color: _muted, fontSize: 12),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: [
                for (final punch in [
                  SpeedPunch.jab,
                  SpeedPunch.cross,
                  SpeedPunch.rearHook,
                  SpeedPunch.rearUppercut,
                ])
                  ActionChip(
                    label: Text(punch.label),
                    onPressed: () => setState(() {
                      _speedPunch = punch;
                      _studyIndex = 0;
                    }),
                  ),
              ],
            ),
          ],
        ],
      ),
      footer: progress.current.topSpeed == null
          ? 'Record this punch type on the watch to measure your progress.'
          : 'Top speed ${progress.current.topSpeed!.toStringAsFixed(1)} m/s · ${progress.current.clippedCount} possibly clipped punches',
    );
  }

  Widget _studyCard(SpeedStudy study, int index) {
    final active = index == _studyIndex;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .16),
        border: Border.all(
          color: active ? _accent.withValues(alpha: .6) : Colors.white12,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  study.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              ChoiceChip(
                label: Text(active ? 'On graph' : 'Show'),
                selected: active,
                onSelected: (_) => setState(() => _studyIndex = index),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _cohort(study.lower, active ? _muted : Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _cohort(study.higher, active ? _accent : Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            study.method,
            style: const TextStyle(fontSize: 12, color: _muted),
          ),
          const SizedBox(height: 5),
          Text(
            study.finding,
            style: const TextStyle(fontSize: 12, color: _muted),
          ),
          TextButton.icon(
            onPressed: () async {
              final opened = await launchUrl(
                Uri.parse(study.url),
                mode: LaunchMode.externalApplication,
              );
              if (!opened && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Could not open source')),
                );
              }
            },
            icon: const Icon(Icons.open_in_new, size: 14),
            label: const Text('Read study'),
          ),
        ],
      ),
    );
  }

  Widget _cohort(CohortSpeed cohort, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(cohort.label, style: const TextStyle(color: _muted, fontSize: 12)),
      const SizedBox(height: 5),
      Text(
        '${cohort.mean.toStringAsFixed(1)} ± ${cohort.sd.toStringAsFixed(1)}',
        style: TextStyle(
          color: color,
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );

  Widget _summary(String label, String value, String unit) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: _panel,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10,
            letterSpacing: 1,
            color: _muted,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          value,
          style: const TextStyle(
            fontSize: 32,
            color: _accent,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
        const SizedBox(height: 6),
        Text(unit, style: const TextStyle(fontSize: 12, color: _muted)),
      ],
    ),
  );

  Widget _chartCard({
    required String title,
    required String subtitle,
    required Widget child,
    required String footer,
  }) => Container(
    decoration: BoxDecoration(
      color: _panel,
      borderRadius: BorderRadius.circular(22),
    ),
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(subtitle, style: const TextStyle(fontSize: 12, color: _muted)),
        const SizedBox(height: 20),
        child,
        const SizedBox(height: 12),
        Text(footer, style: const TextStyle(fontSize: 12, color: _muted)),
      ],
    ),
  );
}

class _DailyBars extends StatelessWidget {
  const _DailyBars({
    required this.days,
    required this.values,
    required this.color,
    required this.integer,
    this.references = const [],
  });
  final List<DailyTraining> days;
  final List<double?> values;
  final Color color;
  final bool integer;
  final List<CohortSpeed> references;

  @override
  Widget build(BuildContext context) {
    final maximum = [
      ...values.whereType<double>(),
      ...references.map((reference) => reference.mean),
    ].fold(0.0, math.max);
    final interval = math.max(1.0, (maximum / 4).ceilToDouble());
    final maxY = math.max(interval * 4, (maximum / interval).ceil() * interval);
    return SizedBox(
      height: 185,
      child: BarChart(
        BarChartData(
          maxY: maxY,
          minY: 0,
          alignment: BarChartAlignment.spaceAround,
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              for (var i = 0; i < references.length; i++)
                if (i == 0 || references[i].mean != references[i - 1].mean)
                  HorizontalLine(
                    y: references[i].mean,
                    color: i == 0 ? _muted : _accent,
                    strokeWidth: 1.5,
                    dashArray: [5, 4],
                  ),
            ],
          ),
          barGroups: [
            for (var i = 0; i < days.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: values[i] ?? 0,
                    color: color,
                    width: days.length == 7 ? 19 : 5,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(4),
                    ),
                  ),
                ],
              ),
          ],
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: interval,
            getDrawingHorizontalLine: (_) =>
                const FlLine(color: Colors.white12, strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 34,
                interval: interval,
                getTitlesWidget: (value, meta) => Text(
                  value.toStringAsFixed(0),
                  style: const TextStyle(color: _muted, fontSize: 10),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 25,
                getTitlesWidget: (value, meta) {
                  final i = value.toInt();
                  if (i < 0 ||
                      i >= days.length ||
                      (days.length > 7 &&
                          i != 0 &&
                          i != 7 &&
                          i != 14 &&
                          i != 21 &&
                          i != days.length - 1)) {
                    return const SizedBox.shrink();
                  }
                  final date = days[i].date;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${date.day}/${date.month}',
                      style: const TextStyle(fontSize: 10, color: _muted),
                    ),
                  );
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => color,
              getTooltipItem: (group, groupIndex, rod, rodIndex) {
                final date = days[group.x].date;
                final val = values[group.x];
                final text = val == null
                    ? 'No speed'
                    : integer
                    ? '${val.toInt()} punches'
                    : '${val.toStringAsFixed(1)} m/s';
                return BarTooltipItem(
                  '${date.day}/${date.month}\n$text',
                  const TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _MixBar extends StatelessWidget {
  const _MixBar({
    required this.label,
    required this.count,
    required this.total,
  });
  final String label;
  final int count, total;
  @override
  Widget build(BuildContext context) {
    final fraction = count / total;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label, style: const TextStyle(color: Colors.white)),
              ),
              Text(
                '$count  ·  ${(fraction * 100).round()}%',
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 5),
          LinearProgressIndicator(
            value: fraction,
            minHeight: 7,
            borderRadius: BorderRadius.circular(5),
            backgroundColor: Colors.white10,
            color: label == 'Manual' || label == 'Unknown' ? _muted : _accent,
          ),
        ],
      ),
    );
  }
}
