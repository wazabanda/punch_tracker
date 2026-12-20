# Punch Tracker — agent handover

This repository contains an Android phone companion and a Wear OS watch app for tracking boxing punches, approximate pre-impact fist speed, punch mix, and improvement over training weeks. Read this handover, [README.md](README.md) (public overview) and [docs/GUIDE.md](docs/GUIDE.md) before continuing development. The guide contains setup, device testing, recording format, and the primary research references.

## User and hardware

- The user boxes Monday to Friday and wants practical feedback during training as well as longitudinal progress.
- Target devices are a Samsung Galaxy Watch4 (tested SM-R870, Android 32-bit ARM / `armeabi-v7a`) and a Google Pixel 8 Pro (ARM64). The actual connected watch reports a 450×450 physical-pixel round display.
- The watch is worn on one wrist at a time. Preserve explicit wrist and stance selection, lead/rear labelling, and eventual multi-source support via the `PunchSource` interface.
- The user wants to see calibration instructions and live practice counts on the phone because their wrist is difficult to look at in guard.
- The user's original brief requests work in milestones with a concise report and real-hardware testing instructions after each milestone. They have explicitly prioritized companion diagnostics, detection, simple counts, graphs, research benchmarks, and mirrored displays ahead of full structured sessions.

## Repository map

| Path | Responsibility |
| --- | --- |
| `packages/punch_core/lib/punch_core.dart` | Pure Dart protocol models, wrist/stance, sensor-source interface, punch events, calibration and practice mirror updates |
| `packages/punch_core/lib/detection.dart` | Vector math, gravity filter, guard and axis calibration, state machine, features, rule-based classifier, versioned detector thresholds |
| `packages/punch_core/bin/replay.dart` | Replay recorded CSV with calibration and optional configuration |
| `packages/punch_core/test/` | Synthetic detector tests and fixture README |
| `watch_app/lib/main.dart` | Wear OS idle and debug recorder UI, shared circular layout |
| `watch_app/lib/detection_screen.dart` | Watch Practice, per-wrist calibration, live count, speed, watch-authoritative mirror updates |
| `watch_app/android/app/src/main/kotlin/dev/punchtracker/punch_tracker/` | Native sensor stream, CSV recording, preference storage, Data Layer transport and background ping service |
| `phone_app/lib/main.dart` | Counter, Progress, Debug navigation, detector tuning, automatic full-screen watch mirrors |
| `phone_app/lib/wear_source.dart` | Wearable message receipt, source discovery, history, deduplication, recording sync, calibration/practice state |
| `phone_app/lib/training.dart` | Saved event and manual count models, date bucketing, statistics |
| `phone_app/lib/progress_screen.dart` | fl_chart volume, speed, mix, per-type research references and previous-period comparisons |
| `phone_app/lib/speed_benchmarks.dart` | Sourced study cohorts, technique matching, comparable-period speed changes |
| `phone_app/lib/calibration_mirror.dart`, `practice_mirror.dart` | Large glanceable phone displays for watch calibration and practice |
| `phone_app/android/app/src/main/kotlin/dev/punchtracker/punch_tracker/MainActivity.kt` | Phone native Data Layer client, durable event files, manual counter storage, keep-screen-on bridge |

Both Flutter apps depend on the pure Dart package by relative path. Keep motion processing in Dart and use Kotlin for Android-specific hardware or Data Layer integration.

## Status and milestones

- **M1 recorder:** implemented. Native accelerometer and gyroscope listener requests 200 Hz. The Debug screen reports actual rates and ranges, saves labelled CSV plus JSON metadata, and supports ADB export.
- **M2 detection:** implemented. Three-second stationary guard hold followed by a controlled straight extension learns the forearm direction for the chosen wrist. Practice shows count, last type, speed and guard. Rule-based classifier and synthetic tests are in punch_core.
- **M3 link:** implemented and verified on the real devices. Versioned MessageClient communications deliver punch and status events. DataClient assets carry recordings. Matching application ID and signing are mandatory. Background service can answer a ping when the watch UI is asleep.
- **Counter and progress:** implemented early at the user's request. Phone displays today's counts, latest practice, manual +1 and undo, historical daily volume, speed and punch mix over 7/28 days, wrist and speed-type filtering, published reference lines, and relative change against the previous matched period.
- **Calibration and Practice mirrors:** implemented. The watch sends stage/progress and authoritatively reports practice count, time, last type/speed and guard. The phone displays large full-screen prompts and holds its screen awake during connected activity. The watch and phone widget tests cover the flow and ordered status updates. Both mirror APKs were installed successfully on the Pixel and Watch4. Physical testing confirmed the phone displayed the live guard countdown and the watch saved calibration. Both screens subsequently displayed four punches and the same estimated speed (2.3 m/s).
- **M4 sessions:** pending. Phone-source-of-truth interval plan, prep/work/rest timing, round boundaries, pause/skip/end, watch vibrations, wrist blocks, calibration preflight, presets and Drift session/round storage.
- **M5 progression:** basic graphs and counter history already exist. Structured round/session summaries, fatigue graphs, all-data CSV export, more history filters and units/reset settings are outstanding.
- **M6 Python analysis:** pending. Use Chaquopy only in phone Android app for offline post-session or trend analysis and optional classifier training. File-in/JSON-out contract, background execution, caching, dependency pinning and typed results are in the original brief. Live detection stays in pure Dart.

### Observed hardware results

The watch and phone successfully communicated over Data Layer and the phone durably saved seven real punches in an early hardware test. The watch reported 100 Hz for both sensors and ±8 g maximum accelerometer range. All seven then recorded were labelled unknown and marked possibly clipped. The test confirms event delivery and counting. Classification and speed accuracy need labelled recordings and threshold tuning.

The speed benchmarks are group averages from three published studies with different methods, not universal ranking thresholds. The full citations and numbers are in docs/GUIDE.md and the app. The watch's axial speed integration is approximate and particularly uncertain for curved punches. Preserve clipping flags and outlier handling.

## Build and verify

Use Flutter 3.35.7 / Dart 3.9.2 with JDK 17 and the Android SDK. On the original Linux workstation, the default `flutter` on PATH was an obsolete Flutter 3.0. The modern installed SDK was at `~/fvm/versions/3.35.7/bin`. Select the appropriate local SDK on other machines.

Run independently from repository root:

```sh
(cd packages/punch_core && dart pub get && dart analyze && dart test)
(cd watch_app && flutter pub get && flutter analyze && flutter test && flutter build apk --debug --target-platform android-arm)
(cd phone_app && flutter pub get && flutter analyze && flutter test && flutter build apk --debug --target-platform android-arm64)
```

For newer 64-bit watches or a multi-ABI APK use `--target-platform android-arm,android-arm64`. The tested Watch4 needs 32-bit ARM support. Both APKs are generated in each app's `build/app/outputs/flutter-apk/app-debug.apk`.

Recent automated verification: core analysis clean with 11 tests; watch Flutter analysis clean with 2 widget tests; phone Flutter analysis clean with 6 tests. Both current APKs built successfully. Verify fresh builds after code changes.

### Device installation

```sh
adb devices -l
adb mdns services
adb connect WATCH_IP:CONNECTION_PORT
adb -s WATCH_SERIAL install -r watch_app/build/app/outputs/flutter-apk/app-debug.apk
adb -s PHONE_SERIAL install -r phone_app/build/app/outputs/flutter-apk/app-debug.apk
adb -s WATCH_SERIAL shell am start -n dev.punchtracker.punch_tracker/.MainActivity
adb -s PHONE_SERIAL shell am start -n dev.punchtracker.punch_tracker/.MainActivity
```

Wireless debugging ports change whenever the watch's debugging connection is restarted or Wi-Fi sleeps. Ask for the current IP:connection-port shown on the watch's main Wireless debugging screen if the old port fails. The pairing code/port is different; use `adb pair` only if workstation pairing is needed. Bluetooth pairing to the phone does not itself establish workstation ADB access. Watch Wi-Fi APK installation may take roughly a minute.

Both apps must retain the same application ID `dev.punchtracker.punch_tracker` and matching signing certificate for Data Layer messages. The debug builds use the same local debug keystore. Keep keys private. `adb install -r` preserves app data, and avoids losing the user's saved training and calibration.

## Transport and storage details

- Data Layer protocol payloads have `v: 1`. Punch events use `/punch`, acknowledgements `/punch/ack`, status `/status`, configuration `/config/update`, connection probe `/debug/ping`, recording assets `/debug/recording/<id>`.
- Watch publishes live `/calibration/status` and `/practice/status` messages with unique activity IDs and monotonically increasing revisions. Periodic `/status` includes latest calibration and practice state for recovery. Phone ignores stale revisions and older activities, shows the watch's exact count, and saves punch events separately. Completion is emitted after calibration persistence succeeds. No remote start/stop for structured round sessions yet.
- Native watch motion data uses raw acceleration m/s² and gyro rad/s with monotonic sensor timestamps. Flutter receives batches of six accel rows and latest time-compatible gyro. Debug files preserve asynchronous full-rate sensor events, gravity estimate and clip flags.
- Watch private storage: `files/recordings/` for CSV + labelled JSON sidecars, `files/calibrations/<wrist>.json` for export, preferences file `detection` for active calibration/config, `files/punch_outbox/` for unacknowledged compact events. Outbox retries in bounded batches; files are removed when acknowledged by phone.
- Phone private storage: `files/punch_events/` for deduplicated saved events, `files/manual_punches/` for explicit manual counts, `files/recordings/` for received CSV/JSON. Native IO is off the UI thread. Existing punch event files must be imported into Drift when implementing M4, preserving source/session/timestamp deduplication. Manual counts have no measured speed, wrist or classified type.
- Watch `practice-<microsecond wall clock>` session IDs allow the phone to group delayed watch events by practice start date. Historical records without a wall-clock timestamp fall back to the file's saved time.
- Debug CSV columns are documented in docs/GUIDE.md. Only accel rows should feed the detector, with timestamp-valid gyro; preserve the raw gyro rows for offline analysis and classifier training.
- The watch keeps the display awake only during an open Debug, calibration or Practice screen. Native sensors stop when its activity pauses. A foreground service/Ongoing Activity remains necessary for robust screen-off training.

## Continue from here

The mirror was verified on real hardware after installation. For future regression testing: open Punch Tracker on both devices, open Practice on watch, select wrist/stance and recalibrate. The phone should show the live guard countdown, straight-punch prompt and saved confirmation. Start Practice on watch and check that phone shows the same live count, punch type, speed and timer. Finish and verify the phone returns to Counter with persisted punches.

After confirming the mirror, the next major milestone in the original plan is structured M4 interval sessions and Drift migration. Preserve the recorder, local practice and manual counter during that work. Add session/round commands and vibration cues through the existing typed protocol rather than creating an incompatible transport. For detector tuning, collect labelled jab/cross/hook/uppercut CSVs, idle/guard and slow-arm-raise recordings from both wrists and use saved calibration with the replay harness. The user wants practical progress based on their own consistent training measurements.
