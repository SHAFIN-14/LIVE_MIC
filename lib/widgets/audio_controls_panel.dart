import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/audio_device_info.dart';
import '../theme/app_theme.dart';

class AudioControlsPanel extends StatelessWidget {
  const AudioControlsPanel({
    super.key,
    required this.state,
    required this.onGainChanged,
    required this.onVolumeChanged,
    required this.onNoiseSuppressionChanged,
    required this.onAntiFeedbackChanged,
  });

  final AudioEngineState state;
  final ValueChanged<double> onGainChanged;
  final ValueChanged<double> onVolumeChanged;
  final ValueChanged<bool> onNoiseSuppressionChanged;
  final ValueChanged<bool> onAntiFeedbackChanged;

  String _formatGainDb(double gain) {
    if (gain <= 0.01) return '-∞ dB';
    final db = 20.0 * (math.log(gain) / math.ln10);
    final sign = db >= 0 ? '+' : '';
    return '$sign${db.toStringAsFixed(1)} dB';
  }

  @override
  Widget build(BuildContext context) {
    final gainPercent = (state.gain * 100).round();
    final volumePercent = (state.systemVolume * 100).round();
    final isHighGain = state.gain > 1.75;

    return Column(
      children: [
        // Mic Gain Card
        Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.tune_rounded,
                    color: AppColors.cyan,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Mic Gain',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: (isHighGain ? AppColors.amber : AppColors.cyan)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '$gainPercent%  (${_formatGainDb(state.gain)})',
                      style: TextStyle(
                        color: isHighGain ? AppColors.amber : AppColors.cyan,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              SliderTheme(
                data: Theme.of(context).sliderTheme.copyWith(
                      activeTrackColor:
                          isHighGain ? AppColors.amber : AppColors.cyan,
                    ),
                child: Slider(
                  value: state.gain.clamp(0.0, 3.0),
                  min: 0.0,
                  max: 3.0,
                  divisions: 60,
                  onChanged: onGainChanged,
                ),
              ),
              Row(
                children: [
                  _GainPresetChip(
                    label: '100%',
                    active: (state.gain - 1.0).abs() < 0.06,
                    onTap: () => onGainChanged(1.0),
                  ),
                  const SizedBox(width: 8),
                  _GainPresetChip(
                    label: '160%',
                    active: (state.gain - 1.6).abs() < 0.06,
                    onTap: () => onGainChanged(1.6),
                  ),
                  const SizedBox(width: 8),
                  _GainPresetChip(
                    label: '220% PA',
                    active: (state.gain - 2.2).abs() < 0.06,
                    onTap: () => onGainChanged(2.2),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Speaker Output Volume Card
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.volume_up_rounded,
                    color: AppColors.emerald,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Speaker Volume',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$volumePercent%',
                    style: const TextStyle(
                      color: AppColors.emerald,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              SliderTheme(
                data: Theme.of(context).sliderTheme.copyWith(
                      activeTrackColor: AppColors.emerald,
                    ),
                child: Slider(
                  value: state.systemVolume.clamp(0.0, 1.0),
                  min: 0.0,
                  max: 1.0,
                  onChanged: onVolumeChanged,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Noise Suppression & Anti-Feedback Toggles
        Row(
          children: [
            Expanded(
              child: _FeatureToggleTile(
                icon: Icons.noise_aware_rounded,
                title: 'Noise Filter',
                subtitle: state.hwNoiseSuppressorAvailable
                    ? 'HW + Voice Gate'
                    : 'DSP Voice Gate',
                value: state.noiseSuppression,
                accent: AppColors.cyan,
                onChanged: onNoiseSuppressionChanged,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _FeatureToggleTile(
                icon: Icons.shield_rounded,
                title: 'Anti-Feedback',
                subtitle: state.hwAecAvailable
                    ? 'AEC + Notch Guard'
                    : 'Notch + Limiter',
                value: state.antiFeedback,
                accent: AppColors.emerald,
                onChanged: onAntiFeedbackChanged,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _GainPresetChip extends StatelessWidget {
  const _GainPresetChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: active
            ? AppColors.cyan.withValues(alpha: 0.16)
            : AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: active
                    ? AppColors.cyan.withValues(alpha: 0.6)
                    : AppColors.border,
              ),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: active ? AppColors.cyan : AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatureToggleTile extends StatelessWidget {
  const _FeatureToggleTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.accent,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final Color accent;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => onChanged(!value),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: value ? accent.withValues(alpha: 0.42) : AppColors.border,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          icon,
                          size: 16,
                          color: value ? accent : AppColors.textMuted,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: value,
                onChanged: onChanged,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
