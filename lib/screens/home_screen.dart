import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/live_mic_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/audio_controls_panel.dart';
import '../widgets/audio_level_meter.dart';
import '../widgets/device_and_settings_sheets.dart';
import '../widgets/live_mic_button.dart';
import '../widgets/output_status_banner.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.controller});

  final LiveMicController? controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late final LiveMicController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? LiveMicController();
    _controller.init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _controller.onAppResumed();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  Future<void> _handleToggleMic() async {
    HapticFeedback.mediumImpact();
    final perm = await _controller.toggleStreaming();
    if (!mounted) return;

    if (perm == MicPermissionResult.permanentlyDenied) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: AppColors.border),
          ),
          title: const Text('Microphone Permission Needed'),
          content: const Text(
            'Live Mic needs microphone access to capture your voice and play it through your Bluetooth speaker. Please enable Microphone permission in App Settings.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _controller.openAppSettingsPage();
              },
              child: const Text('Open Settings'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _handleToggleMute() async {
    HapticFeedback.selectionClick();
    await _controller.toggleMute();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final state = _controller.state;
        final notice = _controller.bannerNotice;

        return Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.cyan.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: AppColors.cyan.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Icon(
                          Icons.mic_rounded,
                          color: AppColors.cyan,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Live Mic',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                          ),
                          Text(
                            'Wireless Bluetooth PA',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () =>
                            showDeviceRoutingSheet(context, _controller),
                        tooltip: 'Audio Devices',
                        icon: const Icon(
                          Icons.speaker_group_rounded,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      IconButton(
                        onPressed: () =>
                            showAudioSettingsSheet(context, _controller),
                        tooltip: 'Audio Settings',
                        icon: const Icon(
                          Icons.settings_rounded,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OutputStatusBanner(
                          state: state,
                          onTapDevices: () =>
                              showDeviceRoutingSheet(context, _controller),
                          onTapBluetoothSettings:
                              _controller.openBluetoothSettings,
                        ),
                        if (notice != null) ...[
                          const SizedBox(height: 10),
                          _NoticeBanner(
                            message: notice,
                            showOpenSettings:
                                _controller.micPermissionPermanentlyDenied,
                            onOpenSettings: _controller.openAppSettingsPage,
                            onDismiss: _controller.clearBannerNotice,
                          ),
                        ],
                        const SizedBox(height: 16),
                        Center(
                          child: LiveMicButton(
                            isRunning: state.isRunning,
                            isMuted: state.isMuted,
                            isBusy: _controller.isBusy,
                            outputName: state.activeOutputDevice.name,
                            meterListenable: _controller.meterNotifier,
                            onToggleMic: _handleToggleMic,
                            onToggleMute: _handleToggleMute,
                          ),
                        ),
                        const SizedBox(height: 18),
                        AudioLevelMeter(
                          isRunning: state.isRunning,
                          isMuted: state.isMuted,
                          meterListenable: _controller.meterNotifier,
                        ),
                        const SizedBox(height: 12),
                        AudioControlsPanel(
                          state: state,
                          onGainChanged: _controller.setGain,
                          onVolumeChanged: _controller.setSystemVolume,
                          onNoiseSuppressionChanged:
                              _controller.setNoiseSuppression,
                          onAntiFeedbackChanged: _controller.setAntiFeedback,
                        ),
                      ],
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

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({
    required this.message,
    required this.showOpenSettings,
    required this.onOpenSettings,
    required this.onDismiss,
  });

  final String message;
  final bool showOpenSettings;
  final VoidCallback onOpenSettings;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.amber.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.amber.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: AppColors.amber,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (showOpenSettings)
            TextButton(
              onPressed: onOpenSettings,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.amber,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('Settings'),
            ),
          IconButton(
            onPressed: onDismiss,
            visualDensity: VisualDensity.compact,
            icon: const Icon(
              Icons.close_rounded,
              size: 16,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
