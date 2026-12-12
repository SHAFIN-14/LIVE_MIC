import 'package:flutter/material.dart';

import '../models/audio_device_info.dart';
import '../services/live_mic_controller.dart';
import '../theme/app_theme.dart';

Future<void> showDeviceRoutingSheet(
  BuildContext context,
  LiveMicController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return AnimatedBuilder(
        animation: controller,
        builder: (ctx, _) {
          final state = controller.state;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Audio Devices',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: controller.refreshDevices,
                        tooltip: 'Refresh devices',
                        icon: const Icon(
                          Icons.refresh_rounded,
                          color: AppColors.cyan,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Bluetooth speakers, wired headphones, and phone speaker are detected automatically.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: controller.openBluetoothSettings,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.cyan,
                        side: BorderSide(
                          color: AppColors.cyan.withValues(alpha: 0.45),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.bluetooth_rounded, size: 20),
                      label: const Text(
                        'Open Phone Bluetooth Settings',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'OUTPUT SPEAKER',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _DeviceOptionTile(
                    icon: Icons.auto_awesome_rounded,
                    title: 'Auto (Recommended)',
                    subtitle: 'Bluetooth Speaker → Wired/AUX → Phone Speaker',
                    selected: state.preferredOutputId == -1,
                    onTap: () => controller.setPreferredOutput(-1),
                  ),
                  for (final dev in state.outputDevices)
                    _DeviceOptionTile(
                      icon: _iconForOutput(dev.category),
                      title: dev.name,
                      subtitle: _subtitleForOutput(dev.category),
                      selected: state.preferredOutputId == dev.id,
                      onTap: () => controller.setPreferredOutput(dev.id),
                    ),
                  const SizedBox(height: 18),
                  const Text(
                    'INPUT MICROPHONE',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _DeviceOptionTile(
                    icon: Icons.mic_rounded,
                    title: 'Auto (Phone Microphone)',
                    subtitle: 'Uses your phone mic so BT speakers never lower quality',
                    selected: state.preferredInputId == -1,
                    onTap: () => controller.setPreferredInput(-1),
                  ),
                  for (final dev in state.inputDevices)
                    _DeviceOptionTile(
                      icon: dev.category == AudioDeviceCategory.phone
                          ? Icons.smartphone_rounded
                          : Icons.headset_mic_rounded,
                      title: dev.name,
                      subtitle: dev.category == AudioDeviceCategory.phone
                          ? 'Built-in phone mic'
                          : 'External connected microphone',
                      selected: state.preferredInputId == dev.id,
                      onTap: () => controller.setPreferredInput(dev.id),
                    ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

Future<void> showAudioSettingsSheet(
  BuildContext context,
  LiveMicController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      return AnimatedBuilder(
        animation: controller,
        builder: (ctx, _) {
          final state = controller.state;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Audio & Safety Settings',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'AUDIO BUFFER / LATENCY',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final preset in LatencyPreset.values)
                    _DeviceOptionTile(
                      icon: Icons.speed_rounded,
                      title: preset.label,
                      subtitle: preset.description,
                      selected: state.latencyMode == preset.code,
                      onTap: () => controller.setLatencyMode(preset.code),
                    ),
                  const SizedBox(height: 12),
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: SwitchListTile.adaptive(
                      value: state.pauseOnDisconnect,
                      onChanged: controller.setPauseOnDisconnect,
                      title: const Text(
                        'Auto-Stop on Speaker Disconnect',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Prevents sudden phone speaker howling if Bluetooth turns off mid-speech',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'ENGINE DIAGNOSTICS',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.bg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        _DiagRow(
                          label: 'Sample Rate',
                          value: '${(state.sampleRate / 1000).toStringAsFixed(1)} kHz PCM',
                        ),
                        const SizedBox(height: 6),
                        _DiagRow(
                          label: 'Engine Buffer',
                          value: '~${state.latencyMs.round()} ms',
                        ),
                        const SizedBox(height: 6),
                        _DiagRow(
                          label: 'Hardware Noise Suppressor',
                          value: state.hwNoiseSuppressorAvailable
                              ? 'Supported'
                              : 'DSP Fallback',
                        ),
                        const SizedBox(height: 6),
                        _DiagRow(
                          label: 'Hardware Echo Canceler',
                          value: state.hwAecAvailable
                              ? 'Supported'
                              : 'DSP Fallback',
                        ),
                        const SizedBox(height: 6),
                        const _DiagRow(
                          label: 'Network Usage',
                          value: '100% Offline',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

IconData _iconForOutput(AudioDeviceCategory cat) {
  switch (cat) {
    case AudioDeviceCategory.bluetooth:
      return Icons.bluetooth_audio_rounded;
    case AudioDeviceCategory.wired:
      return Icons.headphones_rounded;
    default:
      return Icons.speaker_rounded;
  }
}

String _subtitleForOutput(AudioDeviceCategory cat) {
  switch (cat) {
    case AudioDeviceCategory.bluetooth:
      return 'Wireless Bluetooth audio output';
    case AudioDeviceCategory.wired:
      return 'Wired headphones / AUX / USB audio';
    default:
      return 'Built-in phone speaker';
  }
}

class _DeviceOptionTile extends StatelessWidget {
  const _DeviceOptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected
            ? AppColors.cyan.withValues(alpha: 0.12)
            : AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? AppColors.cyan.withValues(alpha: 0.65)
                    : AppColors.border,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  color: selected ? AppColors.cyan : AppColors.textSecondary,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? AppColors.cyan : AppColors.textMuted,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DiagRow extends StatelessWidget {
  const _DiagRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
