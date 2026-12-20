import 'package:flutter/material.dart';
import 'package:punch_core/punch_core.dart';

const _accent = Color(0xFFCAFA55);
const _surface = Color(0xFF20241E);
const _muted = Color(0xFFAEB6A8);

class PracticeMirror extends StatelessWidget {
  const PracticeMirror({
    super.key,
    required this.update,
    required this.fresh,
    required this.onDismiss,
    required this.onReconnect,
  });

  final PracticeUpdate update;
  final bool fresh;
  final VoidCallback onDismiss;
  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context) {
    final complete = update.phase == PracticePhase.complete;
    final waiting = !complete && !fresh;
    final paused = update.phase == PracticePhase.paused;
    final live = !complete && !paused && fresh;
    final minutes = update.elapsedSec ~/ 60;
    final seconds = (update.elapsedSec % 60).toString().padLeft(2, '0');
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: (constraints.maxWidth - 48).clamp(0.0, double.infinity),
            minHeight: (constraints.maxHeight - 40).clamp(0.0, double.infinity),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                complete
                    ? 'PRACTICE COMPLETE'
                    : waiting
                    ? 'WAITING FOR WATCH'
                    : paused
                    ? 'PRACTICE PAUSED'
                    : '● LIVE PRACTICE',
                style: TextStyle(
                  color: live ? _accent : _muted,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '$minutes:$seconds · ${update.wrist.name.toUpperCase()} WRIST',
                style: const TextStyle(
                  color: _muted,
                  fontSize: 16,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(height: 16),
              Semantics(
                label: 'Practice punch count',
                value: '${update.count}',
                child: Text(
                  '${update.count}',
                  style: const TextStyle(
                    color: _accent,
                    fontSize: 112,
                    fontWeight: FontWeight.w900,
                    height: 1,
                  ),
                ),
              ),
              const Text(
                'PUNCHES',
                style: TextStyle(color: _muted, fontSize: 16, letterSpacing: 2),
              ),
              const SizedBox(height: 24),
              Text(
                update.lastType ?? 'Ready to punch',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (update.lastSpeedMs != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${update.lastSpeedMs!.toStringAsFixed(1)} m/s',
                    style: const TextStyle(fontSize: 25, color: _muted),
                  ),
                ),
              if (update.clipped)
                const Text(
                  'Peak g may be clipped',
                  style: TextStyle(color: Colors.amberAccent),
                ),
              if (live) ...[
                const SizedBox(height: 24),
                Container(
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                  child: Text(
                    update.inGuard ? '● In guard' : '○ Return to guard',
                    style: TextStyle(
                      color: update.inGuard ? _accent : _muted,
                      fontSize: 18,
                    ),
                  ),
                ),
              ],
              if (waiting) ...[
                const SizedBox(height: 24),
                const Text(
                  'Last count received from the watch.',
                  style: TextStyle(color: _muted),
                ),
                OutlinedButton(
                  onPressed: onReconnect,
                  child: const Text('Reconnect'),
                ),
                TextButton(onPressed: onDismiss, child: const Text('Dismiss')),
              ] else if (complete) ...[
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: onDismiss,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                  ),
                  child: const Text(
                    'Done',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
