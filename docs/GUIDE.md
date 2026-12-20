# Setup and technical guide

Detailed setup, calibration, recording format, detector notes and speed references for Punch Tracker. Start with the [README](../README.md) for an overview. Commands run from the repository root unless noted.

## M1 — watch recorder

- Idle and Debug / Record screens designed for a round display.
- Native Kotlin sensor listener requests a 5 ms interval (200 Hz) for accelerometer and gyroscope. Actual event rates and hardware maximum ranges appear in Debug.
- Raw readings, filtered gravity, event timestamps and possible saturation flags are saved locally as CSV, with a JSON label/wrist/rate sidecar.
- Debug keeps the display awake while open. Leaving the app stops sensors and finalizes the current recording.
- Export via ADB using a debug build.

The recorder uses Android's sensor APIs directly so both sensor streams and their actual timestamps can be preserved, including asynchronous samples. See the [Android sensor guide](https://developer.android.com/develop/sensors-and-location/sensors/sensors_overview) and [SensorEvent reference](https://developer.android.com/reference/android/hardware/SensorEvent).

## Verification

Both M2 debug APKs built successfully with Flutter 3.35.7 and JDK 17. Static analysis is clean in the core and both Flutter apps. Eleven core tests, two watch widget tests (including calibration and a live punch from mocked native batches), and the phone deduplication test passed. The replay harness detected one jab in a synthetic M1-format CSV. The detector APK was installed on the Galaxy Watch 4 and the companion on the Pixel 8 Pro. Real hardware testing confirmed a Data Layer connection and received punch events. The watch reported 100 Hz accelerometer and gyroscope rates and an ±8 g accelerometer range. Classification and speed accuracy still need comparison against labelled punches. The latest calibration and practice mirror APKs also built and installed on both devices. Automated tests verify mirrored prompts, counts, stale-message rejection, screen-awake control and completion. The physical phone displayed the guard calibration countdown, and the phone and watch later showed four live practice punches with the same 2.3 m/s estimate.

## Prerequisites

- Flutter 3.35.7 / Dart 3.9.2 (or compatible newer versions).
- Android SDK (platform 36, platform tools, build tools, and required NDK provisioned by Flutter), JDK 17, and accepted SDK licenses.
- Wear OS 3 or later (Android API 30 minimum). Check the watch's supported ABI. The APK below includes both 32-bit and 64-bit ARM.
- Computer and watch on the same Wi-Fi network.

Check the tools with `flutter doctor -v` and `adb version`. If multiple Flutter installations exist, ensure the modern version is first on PATH. For example, on a machine using FVM, select Flutter 3.35.7.

## Build

From the repository root:

```sh
cd watch_app
flutter pub get
flutter analyze
flutter test
flutter build apk --debug --target-platform android-arm,android-arm64
```

APK: `watch_app/build/app/outputs/flutter-apk/app-debug.apk`.

## Connect the Galaxy Watch 4

1. In watch Settings, open About watch > Software information, then tap Software version repeatedly to enable Developer options (menu names vary by Wear OS version).
2. Open Developer options. Enable ADB debugging and Wireless debugging (or Debug over Wi-Fi on older firmware).
3. On firmware with wireless pairing, select Pair new device and enter the displayed pairing code when prompted by ADB. Use the connection port displayed on the main wireless-debugging screen for the second command.

```sh
adb pair WATCH_IP:PAIRING_PORT
adb connect WATCH_IP:CONNECTION_PORT
adb devices -l
```

Older firmware may expose a direct IP and port under Debug over Wi-Fi. Connect to that address directly and accept the watch's authorization prompt. See [Wear OS Wi-Fi debugging](https://developer.android.com/training/wearables/get-started/debug-wifi).

From the repository root, with the connected watch serial substituted:

```sh
adb -s WATCH_SERIAL shell getprop ro.product.cpu.abilist
adb -s WATCH_SERIAL install -r watch_app/build/app/outputs/flutter-apk/app-debug.apk
adb -s WATCH_SERIAL shell am start -n dev.punchtracker.punch_tracker/.MainActivity
```

Alternatively, run `flutter run -d WATCH_SERIAL` from `watch_app`.

## Record and test

1. Open Punch Tracker on the watch. Tap **Debug**. Wait a few seconds to see actual accelerometer and gyroscope Hz. Scroll for each sensor's maximum range.
2. Scroll to the tag and wrist controls. Select the worn wrist and a label such as **10 jabs**, **10 crosses**, **Guard / idle**, or **Slow arm raise**.
3. Scroll back to **Record**, hold guard briefly, throw the labelled punches, then tap **Stop & save**. Confirm the saved CSV count increments. Repeat for each punch type and wrist. Include several idle and slow-motion recordings for threshold tuning.
4. Test leaving the app mid-recording. When returning to Debug, the saved count should include the finalized recording and sensor rates should recover.
5. Confirm legibility and tap targets on the actual round watch, monitor the measured rates, and inspect exported timestamps and saturation flags.

Guard calibration and punch classification are available in Practice. Hold guard briefly before each labelled set to provide useful tuning data.

## Export recordings

Files live in private app storage. The debug APK permits `adb shell run-as`, so no storage permission or phone companion is required. Stop the recording before exporting.

```sh
adb -s WATCH_SERIAL shell run-as dev.punchtracker.punch_tracker ls files/recordings
mkdir -p recordings
adb -s WATCH_SERIAL exec-out run-as dev.punchtracker.punch_tracker cat files/recordings/FILE.csv > recordings/FILE.csv
adb -s WATCH_SERIAL exec-out run-as dev.punchtracker.punch_tracker cat files/recordings/FILE.json > recordings/FILE.json
```

Replace FILE with the exact basename from the listing. To export all recordings as a tar archive (including sidecars):

```sh
adb -s WATCH_SERIAL exec-out run-as dev.punchtracker.punch_tracker tar -cf - -C files recordings > recordings.tar
tar -tf recordings.tar
```

A process interruption or write failure can leave a `.csv.partial` file. It contains the rows written up to the interruption, and can be recovered by ADB if needed. Final CSV files have the `.csv` suffix.

### CSV format

```text
t_ms,ax,ay,az,gx,gy,gz,gravity_x,gravity_y,gravity_z,accel_t_ms,gyro_t_ms,event,accel_clipped,gyro_clipped
```

- `t_ms`, `accel_t_ms`, `gyro_t_ms` are milliseconds relative to recording start using the Android monotonic sensor clock, with fractional precision.
- `ax,ay,az` and gravity are m/s². `gx,gy,gz` are rad/s.
- A row is written for **every delivered accelerometer or gyroscope event**. `event` identifies which vector was updated. The other vector is the most recent available reading and its timestamp may be negative at the beginning if sampled during preview. Missing readings are blank. Separate streams using the event column. For accelerometer-based analysis, use accel rows with the latest gyro reading or interpolate gyro timestamps. Sort by sensor timestamp when merging the independent streams.
- Gravity uses a low-pass filter with alpha approximately 0.1 at 100 Hz, adjusted for actual sample timing. It will lag during rapid motion.
- Clip flags are set when any raw axis reaches 95% of the corresponding runtime hardware range. Peak acceleration around impacts is approximate and may be clipped.
- JSON sidecar records the exact label, wrist, measured recording rates, maximum sensor ranges, row count and clipped accelerometer sample count.

The rates displayed while recording are calculated separately from each sensor's event timestamps, as (count - 1) divided by elapsed sensor time. Sensor hardware and Android scheduling determine the achieved rate.

## Screen-off support

M1 intentionally records during an open Debug screen. The activity uses Android's keep-screen-on window flag and unregisters sensors upon pause. For later screen-off sessions, a foreground service with an appropriate service type, partial wake lock as needed, and Wear OS Ongoing Activity will be necessary to sustain capture with the platform's background restrictions. Verify that on real hardware in the sessions milestone.

## Phone link and signing (M3)

The watch's application ID is `dev.punchtracker.punch_tracker`. The phone app uses this exact application ID and must have the same signing certificate. Both debug builds should use the same debug keystore (normally `~/.android/debug.keystore` on the build machine). If building on different machines, securely configure a shared debug keystore. Keep all keystores and passwords out of version control. Release distribution will require matching release signing certificates.

The watch declares the non-standalone manifest flag in preparation for its phone companion. The recorder can be run independently during M1. See [Wear OS Data Layer security requirements](https://developer.android.com/training/wearables/data/overview).

### Build and install the phone companion

From the repository root, with both paired devices visible in ADB:

```sh
cd phone_app
flutter pub get
flutter analyze
flutter test
flutter build apk --debug --target-platform android-arm,android-arm64
adb -s PHONE_SERIAL install -r build/app/outputs/flutter-apk/app-debug.apk
adb -s PHONE_SERIAL shell am start -n dev.punchtracker.punch_tracker/.MainActivity
```

Rebuild and install the updated watch APK using the M1 instructions. Both apps use Google Play services Wearable Data Layer (20.0.1) with the same application ID and debug signing configuration.

### Companion diagnostics

Open Punch Tracker on both the watch and phone. On the phone, open Debug. The watch advertises its capability, answers a versioned `/debug/ping` command with `/status`, and sends sensor status every three seconds while its screen is open. A background message service answers connection checks when the watch app is asleep without starting sensors. The companion displays watch battery, actual accelerometer and gyroscope rates, and maximum accelerometer range.

On the watch, open Debug and save a labelled recording. The watch publishes the finalized CSV as a DataClient asset with its JSON metadata. The phone copies the file into private app storage and displays its tag, wrist, sample rate and row count. Use the share button to send the CSV and its metadata using Android's share sheet. Tap Sync on the phone or Send to phone on the watch to retry transfer. Data items are retained for disconnected synchronization. The phone keeps a separate local copy and deduplicates transfers by watch source and filename.

M3 transport was implemented ahead of M2. The watch now sends versioned punch events during Practice, with a durable local queue that retries unacknowledged punches. The phone stores each event before acknowledging and deduplicates by source, session and watch timestamp. The phone Debug screen includes a detector tuning panel. Structured interval sessions and drift history are due in M4. Open the watch app for motion capture. The background ping service supports verifying the app connection when the display is asleep.

## M2 — Punch detection

### Calibrate and practice

1. Put the watch on the wrist you want to measure and use the same orientation you will box in. Open **Practice**, choose the wrist and your stance, and tap **Calibrate**.
2. Hold your normal guard still for three seconds. Movement restarts the hold. With Punch Tracker open on the phone, a full-screen calibration mirror displays the live countdown and the next instruction, keeping the phone display awake. When the phone shows **Throw one straight**, throw one controlled straight punch in the air. The first acceleration impulse determines the forward forearm axis in the watch's coordinate system. Calibration is saved independently for each wrist, and the phone displays the saved confirmation. If the watch connection drops, the phone displays a waiting state until a fresh calibration status arrives.
3. Tap **Start**, return to guard for at least 300 ms, and throw a set of punches. Both the watch and the phone display the live practice count, elapsed time, last type, estimated speed and guard status. The phone mirrors the watch count independently of stored punch acknowledgements and stays awake while the practice is connected. Unknown punches count toward the total. A clipped acceleration sample is flagged, and the speed estimate has a star if it exceeds the configured plausible range.
4. Tap **Finish**. Repeat with the other wrist and stance if desired. If the watch orientation changes, recalibrate.
5. With the phone companion open, Practice events appear in **Debug → Live punches**. The watch buffers events locally until the phone saves and acknowledges them. Use **Detector tuning** on the phone with the watch app open to adjust thresholds and send them to the watch.

Only the instrumented wrist is measured. The phone app's round timer, wrist-block changes, and persistent session/round history arrive with M4.

### Detector

The pure Dart core receives timestamped accelerometer and gyroscope samples from the existing Kotlin sensor listener, batched in groups of six. It operates independently of Flutter and Android. The accelerometer gravity component is estimated with a gyro-assisted low-pass filter. Android's raw accelerometer at rest points physically upward, so the physical downward gravity direction is the negative of that component. The detector subtracts the measured gravity component for linear acceleration and learns its forearm axis from the calibration extension.

Default guard angle is 25°, hold 300 ms, trigger 2.5 g, maximum punch window 400 ms, refractory period 200 ms. Combination rearming is allowed for up to 1200 ms after a completed punch, once acceleration has dropped below the return threshold and a fresh trigger is observed. These and all feature thresholds are configurable in versioned `DetectorConfig`.

Classification uses linear acceleration direction and rotation energy, with mirrored right-wrist vertical rotation. The pre-deceleration speed estimate integrates linear acceleration along the learned forearm axis and is capped at 15 m/s. This is a wrist-IMU estimate and requires calibration and real recordings for accuracy. Peak g and speed are approximate, particularly for hooks, uppercuts, clipped samples and punches without an observed deceleration. The synthetic tests exercise the rules but do not establish their real-world accuracy.

### Run tests and replay recordings

```sh
cd packages/punch_core
dart pub get
dart analyze
dart test
dart run bin/replay.dart test/fixtures --calibration /path/to/left.json --stance orthodox
```

Export the saved calibration from the watch using a debug build:

```sh
adb -s WATCH_SERIAL exec-out run-as dev.punchtracker.punch_tracker cat files/calibrations/left.json > left.json
```

Copy matching-wrist CSV recordings and their JSON sidecars into `packages/punch_core/test/fixtures/`. The harness accepts a directory or an individual CSV and prints each detected punch and its features as JSON, followed by the count. It reads the accel event rows of the M1 format and checks gyro timestamps. A config JSON can be passed with `--config`. If no explicit calibration is provided, the harness attempts to learn an axis from a three-second guard followed by a straight extension in the recording. Use the saved wrist calibration for reliable replay of other punch types.

### Hardware validation

Start with 10 controlled jabs, 10 crosses on the opposite wrist, hooks, uppercuts, an idle period and slow arm raises. Compare actual counts and classification to the labelled recordings. Review false positives and clipped events before tuning thresholds. Real-world measurements require this hardware test, since synthetic streams alone cannot estimate the Galaxy Watch 4's accuracy.

## Phone counter and progress

- **Counter** shows the total punches today from the watch plus manual additions. Tap **Add punch** to enter a manual count. Undo removes only the most recent manual count from today. Detected punches remain intact.
- **Latest watch practice** shows count, average estimated speed and the most recent punch. Every detected punch is saved before acknowledgement, so closing or updating the companion preserves the count.
- **Progress** shows daily punch volume, daily average measured speed and punch mix over seven or 28 days. Select a wrist to filter detected punches. Manual counts contribute to all-wrist volume and appear separately in punch mix, without an invented speed or wrist.
- Practice events are grouped by the watch's session start date, including events that sync later. Speed outliers are excluded from speed averages and top speed. Possibly clipped punches are counted and flagged.
- The phone can load the previous version's saved punch files, and new manual counts are saved locally. Full interval-plan management and Drift storage are still scheduled for the sessions milestone.

## Published punch-speed references

Progress includes a punch-specific speed filter and the percentage difference against the previous equally long period. The calculation uses the same punch type and wrist filter in both periods. Select a study to display its cohort averages as reference lines.

Values below are published mean peak or reported maximal fist velocities in m/s (mean ± standard deviation).

| Punch | Novice | Experienced | Junior | Elite |
| --- | ---: | ---: | ---: | ---: |
| Jab / lead straight | 6.90 ± 1.10 | 7.90 ± 0.90 | 6.317 ± 0.415 | 7.162 ± 0.475 |
| Cross | 7.60 ± 1.40 | 7.88 ± 1.00 | 8.10 ± 1.30 | 8.10 ± 2.10 |
| Rear hook | 6.60 ± 1.20 | 6.93 ± 0.90 | 8.90 ± 0.90 | 11.20 ± 2.00 |
| Uppercut | 6.34 ± 0.80 | 6.80 ± 0.90 | 7.30 ± 1.00 | 10.20 ± 1.80 |

Novice and experienced values are from 20 less-experienced and 11 experienced adults wearing instrumented gloves for single maximal bag punches. The study found no significant between-group speed difference. The uppercut hand is unspecified in the table. [Menzel & Potthast (2021), Table 6](https://doi.org/10.3390/s21237882).

Junior and elite jab values come from a 16-male-boxer lead-straight study using 200 Hz optical motion capture. [Liu et al. (2022), Results](https://doi.org/10.3389/fphys.2022.1015154).

Junior and elite cross, hook and uppercut values come from 8 junior and 15 elite male boxers using full-body IMUs. The highest-force rear-hand punch was analyzed. The article reports maximal punching velocity and describes impact-time analysis. [Dinu & Louis (2020), Figure 1C and Results](https://doi.org/10.3389/fspor.2020.598861).

Each pair is a separate study's result. Cohorts differ in age, experience, equipment and measurement approach. These averages provide context for individual progress. Boxing skill also depends on technique, accuracy and other performance factors. The app's axial IMU speed is an estimate, particularly for hooks and uppercuts. An unclassified punch stays in the overall speed graph and does not enter a punch-specific benchmark comparison.

## Milestones

1. M1 — watch recorder and ADB export.
2. M2 — pure-Dart detection, classification, calibration and active counter.
3. M3 — phone companion and bidirectional Data Layer.
4. M4 — intervals, wrist blocks, vibration and SQLite storage.
5. M5 — summaries, history, trends and exports.
6. M6 — Chaquopy session/trend analysis and classifier training.
