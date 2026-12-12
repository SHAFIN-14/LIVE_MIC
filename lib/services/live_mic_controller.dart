import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/audio_device_info.dart';

enum MicPermissionResult {
  granted,
  denied,
  permanentlyDenied,
}

abstract class LiveMicBridge {
  Stream<Map<Object?, Object?>> get events;
  Future<Map<Object?, Object?>> getState();
  Future<bool> startMic(Map<String, Object?> args);
  Future<void> stopMic();
  Future<void> setMuted(bool muted);
  Future<void> setGain(double gain);
  Future<void> setNoiseSuppression(bool enabled);
  Future<void> setAntiFeedback(bool enabled);
  Future<void> setLatencyMode(int mode);
  Future<void> setPauseOnDisconnect(bool enabled);
  Future<void> setPreferredOutput(int deviceId);
  Future<void> setPreferredInput(int deviceId);
  Future<void> setSystemVolume(double volume);
  Future<Map<Object?, Object?>> refreshDevices();
  Future<bool> openBluetoothSettings();
}

class MethodChannelLiveMicBridge implements LiveMicBridge {
  static const _methodChannel = MethodChannel('com.livemic.live_mic/audio');
  static const _eventChannel = EventChannel('com.livemic.live_mic/events');

  @override
  Stream<Map<Object?, Object?>> get events => _eventChannel
      .receiveBroadcastStream()
      .where((event) => event is Map)
      .cast<Map<Object?, Object?>>();

  @override
  Future<Map<Object?, Object?>> getState() async {
    final res = await _methodChannel.invokeMethod<Map<Object?, Object?>>('getState');
    return res ?? const {};
  }

  @override
  Future<bool> startMic(Map<String, Object?> args) async {
    final res = await _methodChannel.invokeMethod<bool>('startMic', args);
    return res ?? false;
  }

  @override
  Future<void> stopMic() async {
    await _methodChannel.invokeMethod<void>('stopMic');
  }

  @override
  Future<void> setMuted(bool muted) async {
    await _methodChannel.invokeMethod<void>('setMuted', {'muted': muted});
  }

  @override
  Future<void> setGain(double gain) async {
    await _methodChannel.invokeMethod<void>('setGain', {'gain': gain});
  }

  @override
  Future<void> setNoiseSuppression(bool enabled) async {
    await _methodChannel.invokeMethod<void>('setNoiseSuppression', {'enabled': enabled});
  }

  @override
  Future<void> setAntiFeedback(bool enabled) async {
    await _methodChannel.invokeMethod<void>('setAntiFeedback', {'enabled': enabled});
  }

  @override
  Future<void> setLatencyMode(int mode) async {
    await _methodChannel.invokeMethod<void>('setLatencyMode', {'mode': mode});
  }

  @override
  Future<void> setPauseOnDisconnect(bool enabled) async {
    await _methodChannel.invokeMethod<void>('setPauseOnDisconnect', {'enabled': enabled});
  }

  @override
  Future<void> setPreferredOutput(int deviceId) async {
    await _methodChannel.invokeMethod<void>('setPreferredOutput', {'deviceId': deviceId});
  }

  @override
  Future<void> setPreferredInput(int deviceId) async {
    await _methodChannel.invokeMethod<void>('setPreferredInput', {'deviceId': deviceId});
  }

  @override
  Future<void> setSystemVolume(double volume) async {
    await _methodChannel.invokeMethod<void>('setSystemVolume', {'volume': volume});
  }

  @override
  Future<Map<Object?, Object?>> refreshDevices() async {
    final res = await _methodChannel.invokeMethod<Map<Object?, Object?>>('refreshDevices');
    return res ?? const {};
  }

  @override
  Future<bool> openBluetoothSettings() async {
    final res = await _methodChannel.invokeMethod<bool>('openBluetoothSettings');
    return res ?? false;
  }
}

abstract class PermissionService {
  Future<bool> hasMicrophonePermission();
  Future<MicPermissionResult> requestStartPermissions();
  Future<bool> openSettings();
}

class DefaultPermissionService implements PermissionService {
  @override
  Future<bool> hasMicrophonePermission() async {
    return (await Permission.microphone.status).isGranted;
  }

  @override
  Future<MicPermissionResult> requestStartPermissions() async {
    var micStatus = await Permission.microphone.status;
    if (!micStatus.isGranted) {
      micStatus = await Permission.microphone.request();
    }

    if (micStatus.isPermanentlyDenied) {
      return MicPermissionResult.permanentlyDenied;
    }
    if (!micStatus.isGranted) {
      return MicPermissionResult.denied;
    }

    // Optional supporting permissions on Android 12+/13+ for BT device names & active notification
    try {
      final btStatus = await Permission.bluetoothConnect.status;
      if (btStatus.isDenied) {
        await Permission.bluetoothConnect.request();
      }
    } catch (_) {}

    try {
      final notifStatus = await Permission.notification.status;
      if (notifStatus.isDenied) {
        await Permission.notification.request();
      }
    } catch (_) {}

    return MicPermissionResult.granted;
  }

  @override
  Future<bool> openSettings() => openAppSettings();
}

class LiveMicController extends ChangeNotifier {
  LiveMicController({
    LiveMicBridge? bridge,
    PermissionService? permissions,
    Future<SharedPreferences> Function()? prefsFactory,
  })  : _bridge = bridge ?? MethodChannelLiveMicBridge(),
        _permissions = permissions ?? DefaultPermissionService(),
        _prefsFactory = prefsFactory ?? SharedPreferences.getInstance;

  static const _kGain = 'live_mic_gain';
  static const _kNoiseSuppression = 'live_mic_noise_suppression';
  static const _kAntiFeedback = 'live_mic_anti_feedback';
  static const _kLatencyMode = 'live_mic_latency_mode';
  static const _kPauseOnDisconnect = 'live_mic_pause_on_disconnect';

  final LiveMicBridge _bridge;
  final PermissionService _permissions;
  final Future<SharedPreferences> Function() _prefsFactory;

  final ValueNotifier<AudioMeterSnapshot> meterNotifier =
      ValueNotifier<AudioMeterSnapshot>(const AudioMeterSnapshot());

  AudioEngineState _state = const AudioEngineState();
  AudioEngineState get state => _state;

  bool _hasMicPermission = false;
  bool get hasMicPermission => _hasMicPermission;

  bool _micPermissionPermanentlyDenied = false;
  bool get micPermissionPermanentlyDenied => _micPermissionPermanentlyDenied;

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  String? _bannerNotice;
  String? get bannerNotice => _bannerNotice;

  StreamSubscription<Map<Object?, Object?>>? _eventSub;
  SharedPreferences? _prefs;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    _hasMicPermission = await _permissions.hasMicrophonePermission();
    _prefs = await _prefsFactory();

    _eventSub = _bridge.events.listen(
      _handlePlatformEvent,
      onError: (_) {},
    );

    final rawState = await _bridge.getState();
    var parsed = AudioEngineState.fromMap(rawState);

    if (!parsed.isRunning && _prefs != null) {
      final savedGain = (_prefs!.getDouble(_kGain) ?? 1.0).clamp(0.0, 3.0);
      final savedNs = _prefs!.getBool(_kNoiseSuppression) ?? true;
      final savedAf = _prefs!.getBool(_kAntiFeedback) ?? true;
      final savedLatency = (_prefs!.getInt(_kLatencyMode) ?? 1).clamp(0, 2);
      final savedPause = _prefs!.getBool(_kPauseOnDisconnect) ?? true;

      await _bridge.setGain(savedGain);
      await _bridge.setNoiseSuppression(savedNs);
      await _bridge.setAntiFeedback(savedAf);
      await _bridge.setLatencyMode(savedLatency);
      await _bridge.setPauseOnDisconnect(savedPause);

      parsed = parsed.copyWith(
        gain: savedGain,
        noiseSuppression: savedNs,
        antiFeedback: savedAf,
        latencyMode: savedLatency,
        pauseOnDisconnect: savedPause,
      );
    }

    _state = parsed;
    notifyListeners();
  }

  Future<void> onAppResumed() async {
    _hasMicPermission = await _permissions.hasMicrophonePermission();
    if (_hasMicPermission) {
      _micPermissionPermanentlyDenied = false;
    }
    try {
      final raw = await _bridge.refreshDevices();
      if (raw.isNotEmpty) {
        _applyStateMap(raw);
      }
    } catch (_) {}
    notifyListeners();
  }

  void clearBannerNotice() {
    if (_bannerNotice != null) {
      _bannerNotice = null;
      notifyListeners();
    }
  }

  Future<MicPermissionResult> toggleStreaming() async {
    if (_isBusy) {
      return _hasMicPermission
          ? MicPermissionResult.granted
          : MicPermissionResult.denied;
    }
    _isBusy = true;
    notifyListeners();

    try {
      if (_state.isRunning) {
        await _bridge.stopMic();
        meterNotifier.value = const AudioMeterSnapshot();
        return MicPermissionResult.granted;
      }

      final perm = await _permissions.requestStartPermissions();
      _hasMicPermission = perm == MicPermissionResult.granted;
      _micPermissionPermanentlyDenied =
          perm == MicPermissionResult.permanentlyDenied;

      if (perm != MicPermissionResult.granted) {
        _bannerNotice = perm == MicPermissionResult.permanentlyDenied
            ? 'Microphone permission is blocked. Enable it in App Settings to use Live Mic.'
            : 'Microphone permission is needed to stream your voice.';
        notifyListeners();
        return perm;
      }

      _bannerNotice = null;
      final ok = await _bridge.startMic({
        'gain': _state.gain,
        'noiseSuppression': _state.noiseSuppression,
        'antiFeedback': _state.antiFeedback,
        'latencyMode': _state.latencyMode,
        'pauseOnDisconnect': _state.pauseOnDisconnect,
        'preferredInputId': _state.preferredInputId,
        'preferredOutputId': _state.preferredOutputId,
      });

      if (!ok) {
        _bannerNotice = 'Could not start audio stream. Check connected audio devices.';
      }
      return MicPermissionResult.granted;
    } on PlatformException catch (e) {
      _bannerNotice = e.message ?? 'Audio engine error';
      return MicPermissionResult.denied;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> toggleMute() async {
    if (!_state.isRunning) return;
    final nextMuted = !_state.isMuted;
    _state = _state.copyWith(isMuted: nextMuted);
    notifyListeners();
    await _bridge.setMuted(nextMuted);
  }

  Future<void> setGain(double gain) async {
    final clamped = gain.clamp(0.0, 3.0);
    _state = _state.copyWith(gain: clamped);
    notifyListeners();
    await _bridge.setGain(clamped);
    await _prefs?.setDouble(_kGain, clamped);
  }

  Future<void> setSystemVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    _state = _state.copyWith(systemVolume: clamped);
    notifyListeners();
    await _bridge.setSystemVolume(clamped);
  }

  Future<void> setNoiseSuppression(bool enabled) async {
    _state = _state.copyWith(noiseSuppression: enabled);
    notifyListeners();
    await _bridge.setNoiseSuppression(enabled);
    await _prefs?.setBool(_kNoiseSuppression, enabled);
  }

  Future<void> setAntiFeedback(bool enabled) async {
    _state = _state.copyWith(antiFeedback: enabled);
    notifyListeners();
    await _bridge.setAntiFeedback(enabled);
    await _prefs?.setBool(_kAntiFeedback, enabled);
  }

  Future<void> setLatencyMode(int mode) async {
    final clamped = mode.clamp(0, 2);
    _state = _state.copyWith(latencyMode: clamped);
    notifyListeners();
    await _bridge.setLatencyMode(clamped);
    await _prefs?.setInt(_kLatencyMode, clamped);
  }

  Future<void> setPauseOnDisconnect(bool enabled) async {
    _state = _state.copyWith(pauseOnDisconnect: enabled);
    notifyListeners();
    await _bridge.setPauseOnDisconnect(enabled);
    await _prefs?.setBool(_kPauseOnDisconnect, enabled);
  }

  Future<void> setPreferredOutput(int deviceId) async {
    _state = _state.copyWith(preferredOutputId: deviceId);
    notifyListeners();
    await _bridge.setPreferredOutput(deviceId);
  }

  Future<void> setPreferredInput(int deviceId) async {
    _state = _state.copyWith(preferredInputId: deviceId);
    notifyListeners();
    await _bridge.setPreferredInput(deviceId);
  }

  Future<void> refreshDevices() async {
    final raw = await _bridge.refreshDevices();
    if (raw.isNotEmpty) {
      _applyStateMap(raw);
      notifyListeners();
    }
  }

  Future<void> openBluetoothSettings() => _bridge.openBluetoothSettings();

  Future<void> openAppSettingsPage() => _permissions.openSettings();

  void _handlePlatformEvent(Map<Object?, Object?> event) {
    final type = event['type'] as String?;
    if (type == 'meter') {
      if (_state.isRunning) {
        meterNotifier.value = AudioMeterSnapshot.fromMap(event);
      }
      return;
    }
    _applyStateMap(event);
    notifyListeners();
  }

  void _applyStateMap(Map<Object?, Object?> map) {
    final parsed = AudioEngineState.fromMap(map);
    if (!parsed.isRunning) {
      meterNotifier.value = const AudioMeterSnapshot();
    }
    if (parsed.statusMessage != null && parsed.statusMessage!.isNotEmpty) {
      _bannerNotice = parsed.statusMessage;
    }
    _state = parsed;
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    meterNotifier.dispose();
    super.dispose();
  }
}
