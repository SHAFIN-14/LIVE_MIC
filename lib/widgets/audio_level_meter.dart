import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/audio_device_info.dart';
import '../theme/app_theme.dart';

class AudioLevelMeter extends StatefulWidget {
  const AudioLevelMeter({
    super.key,
    required this.isRunning,
    required this.isMuted,
    required this.meterListenable,
  });

  final bool isRunning;
  final bool isMuted;
  final ValueListenable<AudioMeterSnapshot> meterListenable;

  @override
  State<AudioLevelMeter> createState() => _AudioLevelMeterState();
}

class _AudioLevelMeterState extends State<AudioLevelMeter> {
  double _peakHold = 0.0;
  DateTime _peakTime = DateTime.fromMillisecondsSinceEpoch(0);

  double _normalizeLevel(AudioMeterSnapshot m) {
    if (!widget.isRunning || widget.isMuted) return 0.0;
    // Map -56 dBFS .. 0 dBFS combined with output level into smooth 0..1 visual meter
    final dbNorm = ((m.dbfs + 56.0) / 56.0).clamp(0.0, 1.0);
    final combined = math.max(dbNorm, math.min(1.0, m.output * 1.15));
    return combined;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: ValueListenableBuilder<AudioMeterSnapshot>(
        valueListenable: widget.meterListenable,
        builder: (context, meter, _) {
          final level = _normalizeLevel(meter);
          final now = DateTime.now();
          if (level >= _peakHold) {
            _peakHold = level;
            _peakTime = now;
          } else if (now.difference(_peakTime).inMilliseconds > 850) {
            _peakHold = math.max(level, _peakHold - 0.06);
          }
          if (!widget.isRunning) {
            _peakHold = 0.0;
          }

          const segments = 26;
          final activeCount = (level * segments).round();
          final peakIdx = (_peakHold * (segments - 1)).round();
          final dbLabel = !widget.isRunning
              ? '-- dB'
              : widget.isMuted
                  ? 'MUTED'
                  : '${meter.dbfs.toStringAsFixed(0)} dB';

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    'LIVE INPUT LEVEL',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const Spacer(),
                  if (widget.isRunning && meter.feedbackDetected)
                    _StatusBadge(
                      label: 'NOTCH GUARD',
                      color: AppColors.cyan,
                    ),
                  if (widget.isRunning && meter.limiterActive) ...[
                    const SizedBox(width: 6),
                    _StatusBadge(
                      label: 'LIMITER',
                      color: AppColors.amber,
                    ),
                  ],
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 54,
                    child: Text(
                      dbLabel,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: widget.isRunning && !widget.isMuted
                            ? AppColors.textPrimary
                            : AppColors.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 14,
                child: Row(
                  children: List.generate(segments, (i) {
                    final ratio = i / (segments - 1);
                    final Color activeColor;
                    if (ratio < 0.62) {
                      activeColor = AppColors.emerald;
                    } else if (ratio < 0.84) {
                      activeColor = AppColors.amber;
                    } else {
                      activeColor = AppColors.crimson;
                    }

                    final isLit = i < activeCount;
                    final isPeak =
                        widget.isRunning && _peakHold > 0.03 && i == peakIdx;

                    return Expanded(
                      child: Container(
                        margin: EdgeInsets.only(right: i < segments - 1 ? 3 : 0),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          color: isLit || isPeak
                              ? activeColor
                              : AppColors.surfaceElevated,
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}
