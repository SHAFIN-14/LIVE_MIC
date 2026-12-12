enum AudioDeviceCategory {
  bluetooth,
  wired,
  speaker,
  phone,
  external,
}

AudioDeviceCategory parseDeviceCategory(String? raw) {
  switch (raw) {
    case 'bluetooth':
      return AudioDeviceCategory.bluetooth;
    case 'wired':
      return AudioDeviceCategory.wired;
    case 'speaker':
      return AudioDeviceCategory.speaker;
    case 'phone':
      return AudioDeviceCategory.phone;
    default:
      return AudioDeviceCategory.external;
  }
}

class LiveAudioDevice {
  const LiveAudioDevice({
    required this.id,
    required this.name,
    required this.category,
    required this.type,
  });

  final int id;
  final String name;
  final AudioDeviceCategory category;
  final int type;

  factory LiveAudioDevice.fromMap(Map<Object?, Object?> map) {
    return LiveAudioDevice(
      id: (map['id'] as num?)?.toInt() ?? -1,
      name: (map['name'] as String?) ?? 'Unknown Device',
      category: parseDeviceCategory(map['category'] as String?),
      type: (map['type'] as num?)?.toInt() ?? 0,
    );
  }
}

enum LatencyPreset {
  ultraLow(0, 'Ultra Low', 'Minimal buffer (~10–14 ms). Best for flagship phones.'),
  balanced(1, 'Balanced', 'Recommended (~16–24 ms). Smooth on almost all phones.'),
  stable(2, 'Stable', 'Extra buffer (~30–40 ms) to prevent audio crackling.');

  const LatencyPreset(this.code, this.label, this.description);

  final int code;
  final String label;
  final String description;

  static LatencyPreset fromCode(int code) {
    return LatencyPreset.values.firstWhere(
      (p) => p.code == code,
      orElse: () => LatencyPreset.balanced,
    );
  }
}

class AudioMeterSnapshot {
  const AudioMeterSnapshot({
    this.rms = 0.0,
    this.peak = 0.0,
    this.output = 0.0,
    this.dbfs = -60.0,
    this.limiterActive = false,
    this.feedbackDetected = false,
  });

  final double rms;
  final double peak;
  final double output;
  final double dbfs;
  final bool limiterActive;
  final bool feedbackDetected;

  factory AudioMeterSnapshot.fromMap(Map<Object?, Object?> map) {
    return AudioMeterSnapshot(
      rms: ((map['rms'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
      peak: ((map['peak'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
      output: ((map['output'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0),
      dbfs: ((map['dbfs'] as num?)?.toDouble() ?? -60.0).clamp(-60.0, 0.0),
      limiterActive: (map['limiter'] as bool?) ?? false,
      feedbackDetected: (map['feedback'] as bool?) ?? false,
    );
  }
}

class AudioEngineState {
  const AudioEngineState({
    this.isRunning = false,
    this.isMuted = false,
    this.gain = 1.0,
    this.noiseSuppression = true,
    this.antiFeedback = true,
    this.latencyMode = 1,
    this.pauseOnDisconnect = true,
    this.preferredOutputId = -1,
    this.preferredInputId = -1,
    this.systemVolume = 0.7,
    this.sampleRate = 48000,
    this.latencyMs = 18.0,
    this.hwNoiseSuppressorAvailable = false,
    this.hwAecAvailable = false,
    this.activeOutputDevice = const LiveAudioDevice(
      id: -1,
      name: 'Phone Speaker',
      category: AudioDeviceCategory.speaker,
      type: 2,
    ),
    this.activeInputDevice = const LiveAudioDevice(
      id: -1,
      name: 'Phone Microphone',
      category: AudioDeviceCategory.phone,
      type: 15,
    ),
    this.outputDevices = const [],
    this.inputDevices = const [],
    this.statusMessage,
  });

  final bool isRunning;
  final bool isMuted;
  final double gain;
  final bool noiseSuppression;
  final bool antiFeedback;
  final int latencyMode;
  final bool pauseOnDisconnect;
  final int preferredOutputId;
  final int preferredInputId;
  final double systemVolume;
  final int sampleRate;
  final double latencyMs;
  final bool hwNoiseSuppressorAvailable;
  final bool hwAecAvailable;
  final LiveAudioDevice activeOutputDevice;
  final LiveAudioDevice activeInputDevice;
  final List<LiveAudioDevice> outputDevices;
  final List<LiveAudioDevice> inputDevices;
  final String? statusMessage;

  LatencyPreset get latencyPreset => LatencyPreset.fromCode(latencyMode);

  bool get isBluetoothOutput =>
      activeOutputDevice.category == AudioDeviceCategory.bluetooth;

  bool get isWiredOutput =>
      activeOutputDevice.category == AudioDeviceCategory.wired;

  bool get isPhoneSpeakerOutput =>
      activeOutputDevice.category == AudioDeviceCategory.speaker;

  AudioEngineState copyWith({
    bool? isRunning,
    bool? isMuted,
    double? gain,
    bool? noiseSuppression,
    bool? antiFeedback,
    int? latencyMode,
    bool? pauseOnDisconnect,
    int? preferredOutputId,
    int? preferredInputId,
    double? systemVolume,
    int? sampleRate,
    double? latencyMs,
    bool? hwNoiseSuppressorAvailable,
    bool? hwAecAvailable,
    LiveAudioDevice? activeOutputDevice,
    LiveAudioDevice? activeInputDevice,
    List<LiveAudioDevice>? outputDevices,
    List<LiveAudioDevice>? inputDevices,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return AudioEngineState(
      isRunning: isRunning ?? this.isRunning,
      isMuted: isMuted ?? this.isMuted,
      gain: gain ?? this.gain,
      noiseSuppression: noiseSuppression ?? this.noiseSuppression,
      antiFeedback: antiFeedback ?? this.antiFeedback,
      latencyMode: latencyMode ?? this.latencyMode,
      pauseOnDisconnect: pauseOnDisconnect ?? this.pauseOnDisconnect,
      preferredOutputId: preferredOutputId ?? this.preferredOutputId,
      preferredInputId: preferredInputId ?? this.preferredInputId,
      systemVolume: systemVolume ?? this.systemVolume,
      sampleRate: sampleRate ?? this.sampleRate,
      latencyMs: latencyMs ?? this.latencyMs,
      hwNoiseSuppressorAvailable:
          hwNoiseSuppressorAvailable ?? this.hwNoiseSuppressorAvailable,
      hwAecAvailable: hwAecAvailable ?? this.hwAecAvailable,
      activeOutputDevice: activeOutputDevice ?? this.activeOutputDevice,
      activeInputDevice: activeInputDevice ?? this.activeInputDevice,
      outputDevices: outputDevices ?? this.outputDevices,
      inputDevices: inputDevices ?? this.inputDevices,
      statusMessage:
          clearStatusMessage ? null : (statusMessage ?? this.statusMessage),
    );
  }

  factory AudioEngineState.fromMap(Map<Object?, Object?> map) {
    final activeOutMap = map['activeOutputDevice'] as Map<Object?, Object?>?;
    final activeInMap = map['activeInputDevice'] as Map<Object?, Object?>?;
    final rawOutputs = map['outputDevices'] as List<Object?>? ?? const [];
    final rawInputs = map['inputDevices'] as List<Object?>? ?? const [];

    return AudioEngineState(
      isRunning: (map['isRunning'] as bool?) ?? false,
      isMuted: (map['isMuted'] as bool?) ?? false,
      gain: ((map['gain'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 3.0),
      noiseSuppression: (map['noiseSuppression'] as bool?) ?? true,
      antiFeedback: (map['antiFeedback'] as bool?) ?? true,
      latencyMode: (map['latencyMode'] as num?)?.toInt() ?? 1,
      pauseOnDisconnect: (map['pauseOnDisconnect'] as bool?) ?? true,
      preferredOutputId: (map['preferredOutputId'] as num?)?.toInt() ?? -1,
      preferredInputId: (map['preferredInputId'] as num?)?.toInt() ?? -1,
      systemVolume:
          ((map['systemVolume'] as num?)?.toDouble() ?? 0.7).clamp(0.0, 1.0),
      sampleRate: (map['sampleRate'] as num?)?.toInt() ?? 48000,
      latencyMs: (map['latencyMs'] as num?)?.toDouble() ?? 18.0,
      hwNoiseSuppressorAvailable:
          (map['hwNoiseSuppressorAvailable'] as bool?) ?? false,
      hwAecAvailable: (map['hwAecAvailable'] as bool?) ?? false,
      activeOutputDevice: activeOutMap != null
          ? LiveAudioDevice.fromMap(activeOutMap)
          : const LiveAudioDevice(
              id: -1,
              name: 'Phone Speaker',
              category: AudioDeviceCategory.speaker,
              type: 2,
            ),
      activeInputDevice: activeInMap != null
          ? LiveAudioDevice.fromMap(activeInMap)
          : const LiveAudioDevice(
              id: -1,
              name: 'Phone Microphone',
              category: AudioDeviceCategory.phone,
              type: 15,
            ),
      outputDevices: rawOutputs
          .whereType<Map<Object?, Object?>>()
          .map(LiveAudioDevice.fromMap)
          .toList(growable: false),
      inputDevices: rawInputs
          .whereType<Map<Object?, Object?>>()
          .map(LiveAudioDevice.fromMap)
          .toList(growable: false),
      statusMessage: map['statusMessage'] as String?,
    );
  }
}
