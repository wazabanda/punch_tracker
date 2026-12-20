import 'package:flutter/material.dart';
import 'package:punch_core/punch_core.dart';

const _accent = Color(0xFFCAFA55);
const _surface = Color(0xFF20241E);
const _muted = Color(0xFFAEB6A8);

/// Large, hands-free guidance that follows the watch's live calibration state.
class CalibrationMirror extends StatelessWidget {
  const CalibrationMirror({
    super.key,
    required this.update,
    required this.fresh,
    required this.onDismiss,
    required this.onReconnect,
  });

  final CalibrationUpdate update;
  final bool fresh;
  final VoidCallback onDismiss;
  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context) {
    final waiting = update.phase.active && !fresh;
    final phase = update.phase;
    final title = waiting
        ? 'Waiting for watch'
        : switch (phase) {
            CalibrationPhase.guard => 'Hold your guard',
            CalibrationPhase.extension => 'Throw one straight',
            CalibrationPhase.saving => 'Saving calibration',
            CalibrationPhase.complete => 'Calibration saved',
            CalibrationPhase.cancelled => 'Calibration cancelled',
            CalibrationPhase.failed => 'Calibration failed',
            CalibrationPhase.paused => 'Calibration paused',
          };
    final instruction = waiting
        ? 'Reconnect to the watch for the next instruction.'
        : switch (phase) {
            CalibrationPhase.guard =>
              'Keep your hands still until the countdown finishes.',
            CalibrationPhase.extension =>
              'Extend your ${update.wrist.name} fist straight forward in the air.',
            CalibrationPhase.saving =>
              'Keep still while your guard and punching direction are saved.',
            CalibrationPhase.complete =>
              'Your ${update.wrist.name} wrist is ready. Tap Start on the watch to begin practice.',
            CalibrationPhase.cancelled =>
              'You can start calibration again from Practice on the watch.',
            CalibrationPhase.failed =>
              update.message ??
                  'Start calibration again from Practice on the watch.',
            CalibrationPhase.paused =>
              'Open Practice again on the watch and hold your guard when prompted.',
          };
    final icon = waiting
        ? Icons.watch_outlined
        : switch (phase) {
            CalibrationPhase.guard => Icons.shield_outlined,
            CalibrationPhase.extension => Icons.sports_mma_outlined,
            CalibrationPhase.saving => Icons.save_outlined,
            CalibrationPhase.complete => Icons.check_circle_outline,
            CalibrationPhase.cancelled => Icons.cancel_outlined,
            CalibrationPhase.failed => Icons.error_outline,
            CalibrationPhase.paused => Icons.pause_circle_outline,
          };

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: (constraints.maxWidth - 48).clamp(0.0, double.infinity),
              minHeight: (constraints.maxHeight - 40).clamp(
                0.0,
                double.infinity,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${update.wrist.name.toUpperCase()} WRIST · CALIBRATION',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14,
                    letterSpacing: 1.6,
                    color: _muted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 28),
                if (!waiting && phase == CalibrationPhase.guard)
                  SizedBox.square(
                    dimension: 170,
                    child: Stack(
                      fit: StackFit.expand,
                      alignment: Alignment.center,
                      children: [
                        CircularProgressIndicator(
                          value: update.progress,
                          strokeWidth: 10,
                          color: _accent,
                          backgroundColor: _surface,
                        ),
                        Center(
                          child: Semantics(
                            label: 'Seconds remaining',
                            value: '${update.secondsRemaining}',
                            child: Text(
                              '${update.secondsRemaining}',
                              style: const TextStyle(
                                fontSize: 82,
                                height: 1,
                                fontWeight: FontWeight.w800,
                                color: _accent,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (!waiting && phase == CalibrationPhase.saving)
                  const SizedBox.square(
                    dimension: 100,
                    child: CircularProgressIndicator(
                      color: _accent,
                      strokeWidth: 7,
                    ),
                  )
                else
                  Container(
                    width: 138,
                    height: 138,
                    decoration: BoxDecoration(
                      color: _surface,
                      borderRadius: BorderRadius.circular(70),
                    ),
                    child: Icon(
                      icon,
                      size: 74,
                      color: phase == CalibrationPhase.failed || waiting
                          ? _muted
                          : _accent,
                    ),
                  ),
                const SizedBox(height: 28),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 39,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  instruction,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 21,
                    height: 1.3,
                    color: _muted,
                  ),
                ),
                const SizedBox(height: 24),
                if (!waiting && phase == CalibrationPhase.guard)
                  const Text(
                    'Step 1 of 2',
                    style: TextStyle(
                      color: _accent,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                if (!waiting && phase == CalibrationPhase.extension) ...[
                  const Text(
                    'Step 2 of 2',
                    style: TextStyle(
                      color: _accent,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: update.progress,
                    color: _accent,
                    backgroundColor: _surface,
                    minHeight: 5,
                  ),
                ],
                if (waiting) ...[
                  OutlinedButton(
                    onPressed: onReconnect,
                    child: const Text('Reconnect'),
                  ),
                  TextButton(
                    onPressed: onDismiss,
                    child: const Text('Dismiss'),
                  ),
                ] else if (!phase.active)
                  FilledButton(
                    onPressed: onDismiss,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                    ),
                    child: const Text(
                      'Done',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
