import 'package:flutter/material.dart';

import '../models/audio_device_info.dart';
import '../theme/app_theme.dart';

class OutputStatusBanner extends StatelessWidget {
  const OutputStatusBanner({
    super.key,
    required this.state,
    required this.onTapDevices,
    required this.onTapBluetoothSettings,
  });

  final AudioEngineState state;
  final VoidCallback onTapDevices;
  final VoidCallback onTapBluetoothSettings;

  @override
  Widget build(BuildContext context) {
    final device = state.activeOutputDevice;

    final Color accent;
    final IconData icon;
    final String badge;
    final String subtitle;

    switch (device.category) {
      case AudioDeviceCategory.bluetooth:
        accent = AppColors.cyan;
        icon = Icons.bluetooth_audio_rounded;
        badge = 'BLUETOOTH';
        subtitle = 'Low-latency wireless output ready';
      case AudioDeviceCategory.wired:
        accent = AppColors.emerald;
        icon = Icons.headphones_rounded;
        badge = 'WIRED / AUX';
        subtitle = 'Direct wired output connected';
      default:
        accent = AppColors.amber;
        icon = Icons.volume_up_rounded;
        badge = 'PHONE SPEAKER';
        subtitle = 'Connect a Bluetooth speaker or AUX to avoid feedback';
    }

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTapDevices,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: accent.withValues(alpha: 0.38),
              width: 1.2,
            ),
            gradient: LinearGradient(
              colors: [
                accent.withValues(alpha: 0.11),
                AppColors.surface,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: accent, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badge,
                            style: TextStyle(
                              color: accent,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '~${state.latencyMs.round()} ms buffer',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      device.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (device.category == AudioDeviceCategory.speaker)
                TextButton.icon(
                  onPressed: onTapBluetoothSettings,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.cyan,
                    backgroundColor: AppColors.cyan.withValues(alpha: 0.12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.bluetooth_searching_rounded, size: 16),
                  label: const Text(
                    'Pair BT',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                )
              else
                const Icon(
                  Icons.tune_rounded,
                  color: AppColors.textSecondary,
                  size: 20,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
