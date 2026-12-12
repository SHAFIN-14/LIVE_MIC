import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_mic/models/audio_device_info.dart';
import 'package:live_mic/screens/home_screen.dart';
import 'package:live_mic/services/live_mic_controller.dart';
import 'package:live_mic/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeLiveMicBridge implements LiveMicBridge {
  final StreamController<Map<Object?, Object?>> _events =
      StreamController<Map<Object?, Object?>>.broadcast();

  bool running = false;
  bool muted = false;
  double gain = 1.0;
  bool noiseSuppression = true;
  bool antiFeedback = true;
  int latencyMode = 1;
  bool pauseOnDisconnect = true;
  int preferredOutputId = -1;
  int preferredInputId = -1;
  double systemVolume = 0.7;
  bool bluetoothConnected = true;

  Map<Object?, Object?> buildSnapshot({String? statusMessage}) {
    final btDevice = {
      'id': 10,
      'name': 'JBL Flip 6',
      'category': 'bluetooth',
      'type': 8,
    };
    final speakerDevice = {
      'id': 2,
      'name': 'Phone Speaker',
      'category': 'speaker',
      'type': 2,
    };
    final activeOut = bluetoothConnected ? btDevice : speakerDevice;
    return {
      'type': 'state',
      'isRunning': running,
      'isMuted': muted,
      'gain': gain,
      'noiseSuppression': noiseSuppression,
      'antiFeedback': antiFeedback,
      'latencyMode': latencyMode,
      'pauseOnDisconnect': pauseOnDisconnect,
      'preferredOutputId': preferredOutputId,
      'preferredInputId': preferredInputId,
      'systemVolume': systemVolume,
      'sampleRate': 48000,
      'latencyMs': 18.0,
      'hwNoiseSuppressorAvailable': true,
      'hwAecAvailable': true,
      'activeOutputDevice': activeOut,
      'activeInputDevice': {
        'id': 15,
        'name': 'Phone Microphone',
        'category': 'phone',
        'type': 15,
      },
      'outputDevices': bluetoothConnected ? [btDevice, speakerDevice] : [speakerDevice],
      'inputDevices': [
        {
          'id': 15,
          'name': 'Phone Microphone',
          'category': 'phone',
          'type': 15,
        }
      ],
      'statusMessage': statusMessage,
    };
  }

  void emitMeter({
    double rms = 0.4,
    double peak = 0.7,
    double output = 0.65,
    double dbfs = -12.0,
    bool limiter = false,
    bool feedback = false,
  }) {
    _events.add({
      'type': 'meter',
      'rms': rms,
      'peak': peak,
      'output': output,
      'dbfs': dbfs,
      'limiter': limiter,
      'feedback': feedback,
    });
  }

  @override
  Stream<Map<Object?, Object?>> get events => _events.stream;

  @override
  Future<Map<Object?, Object?>> getState() async => buildSnapshot();

  @override
  Future<bool> startMic(Map<String, Object?> args) async {
    running = true;
    muted = false;
    _events.add(buildSnapshot());
    return true;
  }

  @override
  Future<void> stopMic() async {
    running = false;
    muted = false;
    _events.add(buildSnapshot());
  }

  @override
  Future<void> setMuted(bool value) async {
    muted = value;
    _events.add(buildSnapshot());
  }

  @override
  Future<void> setGain(double value) async {
    gain = value;
  }

  @override
  Future<void> setNoiseSuppression(bool enabled) async {
    noiseSuppression = enabled;
  }

  @override
  Future<void> setAntiFeedback(bool enabled) async {
    antiFeedback = enabled;
  }

  @override
  Future<void> setLatencyMode(int mode) async {
    latencyMode = mode;
  }

  @override
  Future<void> setPauseOnDisconnect(bool enabled) async {
    pauseOnDisconnect = enabled;
  }

  @override
  Future<void> setPreferredOutput(int deviceId) async {
    preferredOutputId = deviceId;
  }

  @override
  Future<void> setPreferredInput(int deviceId) async {
    preferredInputId = deviceId;
  }

  @override
  Future<void> setSystemVolume(double volume) async {
    systemVolume = volume;
  }

  @override
  Future<Map<Object?, Object?>> refreshDevices() async => buildSnapshot();

  @override
  Future<bool> openBluetoothSettings() async => true;

  void dispose() {
    _events.close();
  }
}

class FakePermissionService implements PermissionService {
  FakePermissionService({this.result = MicPermissionResult.granted});

  MicPermissionResult result;
  bool openedSettings = false;

  @override
  Future<bool> hasMicrophonePermission() async =>
      result == MicPermissionResult.granted;

  @override
  Future<MicPermissionResult> requestStartPermissions() async => result;

  @override
  Future<bool> openSettings() async {
    openedSettings = true;
    return true;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Live Mic start, mute, meter update, and stop flow',
      (WidgetTester tester) async {
    final bridge = FakeLiveMicBridge();
    final perms = FakePermissionService();
    final controller = LiveMicController(bridge: bridge, permissions: perms);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildLiveMicTheme(),
        home: HomeScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Live Mic'), findsOneWidget);
    expect(find.text('JBL Flip 6'), findsOneWidget);
    expect(find.text('BLUETOOTH'), findsOneWidget);
    expect(find.text('TAP TO START'), findsOneWidget);

    // Start Mic
    await tester.tap(find.text('TAP TO START'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(controller.state.isRunning, isTrue);
    expect(find.text('LIVE • TAP TO STOP'), findsOneWidget);
    expect(find.text('Mute Mic'), findsOneWidget);

    // Emit live meter reading with limiter & anti-feedback active
    bridge.emitMeter(dbfs: -12.0, output: 0.9, limiter: true, feedback: true);
    await tester.pump();

    expect(find.text('-12 dB'), findsOneWidget);
    expect(find.text('LIMITER'), findsOneWidget);
    expect(find.text('NOTCH GUARD'), findsOneWidget);

    // Mute Mic
    await tester.tap(find.text('Mute Mic'));
    await tester.pump();
    expect(controller.state.isMuted, isTrue);
    expect(find.text('MUTED • STOP'), findsOneWidget);
    expect(find.text('Unmute Mic'), findsOneWidget);

    // Stop Mic
    await tester.tap(find.text('MUTED • STOP'));
    await tester.pump();
    expect(controller.state.isRunning, isFalse);
    expect(find.text('TAP TO START'), findsOneWidget);

    controller.dispose();
    bridge.dispose();
  });

  testWidgets('Permission denied blocks start and shows notice',
      (WidgetTester tester) async {
    final bridge = FakeLiveMicBridge()..bluetoothConnected = false;
    final perms = FakePermissionService(result: MicPermissionResult.denied);
    final controller = LiveMicController(bridge: bridge, permissions: perms);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildLiveMicTheme(),
        home: HomeScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('PHONE SPEAKER'), findsOneWidget);
    expect(find.text('Pair BT'), findsOneWidget);

    await tester.tap(find.text('TAP TO START'));
    await tester.pumpAndSettle();

    expect(controller.state.isRunning, isFalse);
    expect(
      find.text('Microphone permission is needed to stream your voice.'),
      findsOneWidget,
    );

    controller.dispose();
    bridge.dispose();
  });

  test('LiveMicController gain presets and settings persist cleanly', () async {
    final bridge = FakeLiveMicBridge();
    final perms = FakePermissionService();
    final controller = LiveMicController(bridge: bridge, permissions: perms);

    await controller.init();
    await controller.setGain(2.2);
    await controller.setNoiseSuppression(false);
    await controller.setAntiFeedback(false);
    await controller.setLatencyMode(LatencyPreset.ultraLow.code);

    expect(bridge.gain, closeTo(2.2, 0.001));
    expect(bridge.noiseSuppression, isFalse);
    expect(bridge.antiFeedback, isFalse);
    expect(bridge.latencyMode, 0);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('live_mic_gain'), closeTo(2.2, 0.001));
    expect(prefs.getBool('live_mic_noise_suppression'), isFalse);
    expect(prefs.getBool('live_mic_anti_feedback'), isFalse);
    expect(prefs.getInt('live_mic_latency_mode'), 0);

    controller.dispose();
    bridge.dispose();
  });
}
