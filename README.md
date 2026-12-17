# Live Mic — Wireless Bluetooth PA Microphone for Android

**Turn your Android phone into a low-latency, offline wireless microphone for any Bluetooth speaker, wired AUX/headphones, or PA system.**

- **Application ID:** `com.livemic.live_mic`
- **Version:** `1.0.0+1`
- **Platform:** Android (`minSdk 24` / Android 7.0+, `targetSdk 36`, `compileSdk 37`)
- **Framework:** Flutter + Native Kotlin Low-Latency Audio Engine (`AudioRecord` + `AudioTrack`)
- **Connectivity:** 100% Offline (no `INTERNET` permission in manifest)

---

## 1. Key Features

- **Low-Latency Real-Time Streaming:** Captures audio on a dedicated `THREAD_PRIORITY_URGENT_AUDIO` thread via native `AudioRecord` and streams directly to `AudioTrack` (`PERFORMANCE_MODE_LOW_LATENCY`) with zero Dart-bridge PCM overhead.
- **Automatic Bluetooth & Output Detection:** Uses Android `AudioDeviceCallback` and `AudioTrack` routing to automatically detect and route to **Bluetooth A2DP / BLE speakers**, **wired headphones / AUX / USB audio**, or the **phone speaker**.
- **Built-In Noise Suppression & Anti-Feedback DSP:**
  - Attaches hardware `NoiseSuppressor` and `AcousticEchoCanceler` when supported by the device.
  - Zero-allocation native DSP pipeline: DC offset blocker → 90 Hz Butterworth high-pass filter → soft-knee voice noise gate → 256-point FFT howling detector with 2 adaptive peaking notch filters → runaway energy guard → C1-smooth soft-knee brickwall limiter.
- **Large One-Tap Controls & Live VU Meter:**
  - Voice-reactive **Start / Stop** hero button with quick **Mute / Unmute** toggle.
  - 26-segment **Live Input Level** meter with peak hold, real-time `dBFS` readout, and active `NOTCH GUARD` / `LIMITER` indicators.
- **Gain & Speaker Volume Controls:**
  - **Mic Gain (`0%`–`300%`)** with quick presets (`100%`, `160%`, `220% PA`) persisted offline via `shared_preferences`.
  - **Speaker Volume** slider synced with Android `STREAM_MUSIC` and physical volume buttons.
- **Background Foreground Service & Safety:**
  - Keeps streaming when the screen locks or you switch apps using `LiveMicForegroundService` (`microphone|mediaPlayback`) with a persistent notification containing **Mute/Unmute** and **Stop Mic** actions.
  - Optional **Auto-Stop on Speaker Disconnect** guard to prevent sudden phone-speaker feedback if a Bluetooth speaker disconnects mid-speech.
- **Configurable Buffer Presets:** Choose between **Ultra Low** (`~10–14 ms`), **Balanced** (`~16–24 ms`, recommended), and **Stable** (`~30–40 ms`) in Audio Settings.

---

## 2. Repository Layout

```text
LIVE_MIC/
├── lib/
│   ├── main.dart                                 # App entry point, dark system UI setup, LiveMicApp
│   ├── models/
│   │   └── audio_device_info.dart                # Engine state, device models, LatencyPreset, meter snapshots
│   ├── screens/
│   │   └── home_screen.dart                      # Main Live Mic screen & runtime permission prompts
│   ├── services/
│   │   └── live_mic_controller.dart              # State controller, permission handling, MethodChannel/EventChannel bridge
│   ├── theme/
│   │   └── app_theme.dart                        # Dark studio color palette & Material 3 theme
│   └── widgets/
│       ├── audio_controls_panel.dart             # Mic Gain slider/presets, Speaker Volume, Noise Filter & Anti-Feedback switches
│       ├── audio_level_meter.dart                # 26-segment VU meter, peak hold, dBFS & DSP status badges
│       ├── device_and_settings_sheets.dart       # Output/Input router, buffer presets, diagnostics bottom sheets
│       ├── live_mic_button.dart                  # Animated Start/Stop hero button & quick Mute control
│       └── output_status_banner.dart             # Active Bluetooth/Wired/Speaker banner & Pair BT shortcut
├── android/
│   └── app/src/main/
│       ├── AndroidManifest.xml                   # Audio, Bluetooth, foreground service & notification permissions
│       └── kotlin/com/livemic/live_mic/
│           ├── MainActivity.kt                   # Flutter MethodChannel (`com.livemic.live_mic/audio`) & EventChannel (`com.livemic.live_mic/events`)
│           ├── LiveMicAudioEngine.kt             # Low-latency AudioRecord/AudioTrack loop, A2DP routing & audio focus
│           ├── AudioDspProcessor.kt              # Zero-allocation DSP (HPF, noise gate, FFT notch anti-feedback, limiter)
│           └── LiveMicForegroundService.kt       # Foreground service, partial wake lock & notification controls
├── test/
│   └── widget_test.dart                          # Widget & controller tests with fake audio bridge & permissions
├── pubspec.yaml                                  # Flutter dependencies (`permission_handler`, `shared_preferences`)
└── README.md
```

---

## 3. Audio Architecture

```text
Phone Mic (TYPE_BUILTIN_MIC / Wired / USB)
   │  AudioRecord (16-bit PCM mono, 16–48 kHz native output rate)
   ▼
AudioDspProcessor (THREAD_PRIORITY_URGENT_AUDIO, zero heap allocations)
   ├─ 1. DC Offset Blocker (~15 Hz 1-pole HPF)
   ├─ 2. 90 Hz 2nd-order Butterworth High-Pass Filter
   ├─ 3. Soft-Knee Voice Noise Gate (when Noise Filter enabled)
   ├─ 4. 256-pt FFT Howling Detector + 2 Adaptive Notch Filters + Loop Guard (when Anti-Feedback enabled)
   ├─ 5. Smoothed Preamp Gain (0%–300%) + Mute Ramp
   └─ 6. C1-Smooth Soft-Knee Brickwall Limiter
   │
   ▼  AudioTrack (USAGE_MEDIA, CONTENT_TYPE_SPEECH, PERFORMANCE_MODE_LOW_LATENCY)
Bluetooth Speaker (A2DP / BLE) / Wired AUX / USB Audio / Phone Speaker
```

> Keeping `AudioManager.MODE_NORMAL` with `USAGE_MEDIA` ensures Bluetooth speakers use high-quality A2DP playback while recording from the phone's built-in microphone instead of falling back to low-bandwidth Bluetooth HFP/SCO call audio.

---

## 4. Permissions & Privacy

Declared in `android/app/src/main/AndroidManifest.xml`:

| Permission | Purpose |
| --- | --- |
| `RECORD_AUDIO` | Required runtime permission to capture voice from the microphone |
| `MODIFY_AUDIO_SETTINGS` | Manage audio routing, focus, and speaker stream volume |
| `BLUETOOTH` / `BLUETOOTH_ADMIN` (≤ Android 11) & `BLUETOOTH_CONNECT` (Android 12+) | Detect connected Bluetooth speaker names and routing state |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | Keep live audio streaming when screen is locked or app is backgrounded |
| `POST_NOTIFICATIONS` (Android 13+) | Display active Live Mic notification with Mute / Stop controls |
| `WAKE_LOCK` | Prevent CPU sleep from interrupting active voice streaming |

No audio is recorded to disk or transmitted over the internet.

---

## 5. Prerequisites & Setup

- **Flutter SDK:** `3.47.9` (Dart `3.13.7`)
- **JDK:** Java 17 (`JavaVersion.VERSION_17`)
- **Android Build Stack:** Gradle `9.3.1`, Android Gradle Plugin `9.1.0`, Kotlin `2.4.0`
- **Android SDK:** `compileSdk 37`, `targetSdk 36`, `minSdk 24`
- **Dependencies (`pubspec.yaml`):**
  - `permission_handler: ^13.1.1`
  - `shared_preferences: ^2.5.6`

Ensure `android/local.properties` (ignored by Git) points to your local Android SDK and Flutter SDK:

```properties
sdk.dir=C:\\Users\\<YOUR_USER>\\AppData\\Local\\Android\\Sdk
flutter.sdk=C:\\Apps\\flutter
```

---

## 6. Build, Test & Run on Your Phone

### Option 1: Install the Release APK Directly on Your Phone

1. Build the release APK from the project root (`LIVE_MIC/`):
   ```powershell
   flutter pub get
   flutter build apk --release
   ```
   Output APK path: `build/app/outputs/flutter-apk/app-release.apk`

2. Install on your Android phone:
   - **Via USB (ADB):** Enable *Developer options* and *USB debugging* on your phone, connect via USB, verify with `adb devices`, and run:
     ```powershell
     adb install -r build/app/outputs/flutter-apk/app-release.apk
     ```
   - **Without USB:** Copy `build/app/outputs/flutter-apk/app-release.apk` to your phone (via USB file transfer, Nearby Share, etc.), open it in your phone's file manager, allow *Install unknown apps* if prompted, and tap **Install**.

> **Note:** The default release build in `android/app/build.gradle.kts` signs with the debug keystore so anyone can sideload `app-release.apk` directly. Configure a dedicated release keystore before publishing to Google Play.

### Option 2: Run Directly via USB Debugging

```powershell
flutter devices
flutter run --release
```

### Run Static Analysis & Automated Tests

```powershell
flutter analyze
flutter test
```

---

## 7. Tips for Real-World Use (Teaching, Announcements, Events)

1. **Pair your Bluetooth speaker first** in phone Bluetooth settings (or tap **Pair BT** inside the app banner) before tapping **TAP TO START**.
2. **Avoid acoustic feedback:** Keep the phone microphone pointed away from the Bluetooth speaker and avoid holding the phone directly in front of the speaker cone.
3. **Recommended starting settings:** Start with **Mic Gain** at `100%`–`160%`, **Anti-Feedback** enabled, and **Noise Filter** enabled; adjust your Bluetooth speaker's physical volume first before pushing Mic Gain to `220% PA`.
4. **Prevent crackling on budget devices:** If you hear audio stutter over Bluetooth, open **Settings** (top-right gear icon) and switch **Audio Buffer / Latency** from *Balanced* to **Stable**.
