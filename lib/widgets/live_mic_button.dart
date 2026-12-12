import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/audio_device_info.dart';
import '../theme/app_theme.dart';

class LiveMicButton extends StatefulWidget {
  const LiveMicButton({
    super.key,
    required this.isRunning,
    required this.isMuted,
    required this.isBusy,
    required this.outputName,
    required this.meterListenable,
    required this.onToggleMic,
    required this.onToggleMute,
  });

  final bool isRunning;
  final bool isMuted;
  final bool isBusy;
  final String outputName;
  final ValueListenable<AudioMeterSnapshot> meterListenable;
  final VoidCallback onToggleMic;
  final VoidCallback onToggleMute;

  @override
  State<LiveMicButton> createState() => _LiveMicButtonState();
}

class _LiveMicButtonState extends State<LiveMicButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    if (widget.isRunning && !widget.isMuted) {
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant LiveMicButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final shouldAnimate = widget.isRunning && !widget.isMuted;
    if (shouldAnimate && !_pulseController.isAnimating) {
      _pulseController.repeat(reverse: true);
    } else if (!shouldAnimate && _pulseController.isAnimating) {
      _pulseController.stop();
      _pulseController.value = 0;
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color primaryAccent;
    final Color secondaryAccent;
    final IconData centerIcon;
    final String buttonLabel;
    final String statusText;

    if (!widget.isRunning) {
      primaryAccent = AppColors.cyan;
      secondaryAccent = const Color(0xFF0E7490);
      centerIcon = Icons.mic_rounded;
      buttonLabel = 'TAP TO START';
      statusText = 'Microphone off • Tap button to go live';
    } else if (widget.isMuted) {
      primaryAccent = AppColors.amber;
      secondaryAccent = const Color(0xFFB45309);
      centerIcon = Icons.mic_off_rounded;
      buttonLabel = 'MUTED • STOP';
      statusText = 'Mic muted • Still connected to ${widget.outputName}';
    } else {
      primaryAccent = AppColors.emerald;
      secondaryAccent = AppColors.cyan;
      centerIcon = Icons.graphic_eq_rounded;
      buttonLabel = 'LIVE • TAP TO STOP';
      statusText = 'Streaming live to ${widget.outputName}';
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 236,
          height: 236,
          child: ValueListenableBuilder<AudioMeterSnapshot>(
            valueListenable: widget.meterListenable,
            builder: (context, meter, child) {
              return AnimatedBuilder(
                animation: _pulseController,
                builder: (context, _) {
                  final voiceBoost = widget.isRunning && !widget.isMuted
                      ? (meter.output * 26.0) + (_pulseController.value * 10.0)
                      : 0.0;
                  final ringSize = 186.0 + voiceBoost;
                  final outerRingSize = 204.0 + (voiceBoost * 1.15);

                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      if (widget.isRunning)
                        Container(
                          width: outerRingSize,
                          height: outerRingSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: primaryAccent.withValues(
                                alpha: widget.isMuted
                                    ? 0.25
                                    : (0.18 + meter.output * 0.35),
                              ),
                              width: 2,
                            ),
                          ),
                        ),
                      Container(
                        width: ringSize,
                        height: ringSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: primaryAccent.withValues(
                                alpha: widget.isRunning
                                    ? (widget.isMuted
                                        ? 0.24
                                        : 0.26 + meter.output * 0.35)
                                    : 0.14,
                              ),
                              blurRadius: widget.isRunning ? 36 : 22,
                              spreadRadius: widget.isRunning ? 4 : 1,
                            ),
                          ],
                        ),
                      ),
                      child!,
                    ],
                  );
                },
              );
            },
            child: Semantics(
              button: true,
              label: widget.isRunning ? 'Stop microphone' : 'Start microphone',
              child: GestureDetector(
                onTap: widget.isBusy ? null : widget.onToggleMic,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  width: 178,
                  height: 178,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: widget.isRunning
                          ? [
                              primaryAccent.withValues(alpha: 0.92),
                              secondaryAccent.withValues(alpha: 0.92),
                            ]
                          : [
                              AppColors.surfaceElevated,
                              AppColors.surface,
                            ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    border: Border.all(
                      color: widget.isRunning
                          ? Colors.white.withValues(alpha: 0.3)
                          : AppColors.cyan.withValues(alpha: 0.55),
                      width: widget.isRunning ? 2.5 : 2.0,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (widget.isBusy)
                        const SizedBox(
                          width: 36,
                          height: 36,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: AppColors.textPrimary,
                          ),
                        )
                      else
                        Icon(
                          centerIcon,
                          size: 56,
                          color: widget.isRunning
                              ? const Color(0xFF041410)
                              : AppColors.cyan,
                        ),
                      const SizedBox(height: 10),
                      Text(
                        buttonLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                          color: widget.isRunning
                              ? const Color(0xFF041410)
                              : AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.isRunning
                    ? (widget.isMuted ? AppColors.amber : AppColors.emerald)
                    : AppColors.textMuted,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                statusText,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.isRunning
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                  fontSize: 13,
                  fontWeight:
                      widget.isRunning ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
        if (widget.isRunning) ...[
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: widget.onToggleMute,
            style: FilledButton.styleFrom(
              backgroundColor: widget.isMuted
                  ? AppColors.amber.withValues(alpha: 0.2)
                  : AppColors.surfaceElevated,
              foregroundColor:
                  widget.isMuted ? AppColors.amber : AppColors.textPrimary,
              side: BorderSide(
                color: widget.isMuted ? AppColors.amber : AppColors.border,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            icon: Icon(
              widget.isMuted ? Icons.mic_rounded : Icons.mic_off_rounded,
              size: 18,
            ),
            label: Text(
              widget.isMuted ? 'Unmute Mic' : 'Mute Mic',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ],
    );
  }
}
