# Punch Tracker

Punch Tracker turns a Wear OS watch into a boxing punch counter. The watch detects each punch from wrist motion, labels it as a jab, cross, hook or uppercut, and estimates its speed. The Android companion app saves every punch and charts your training over time.

It is a working prototype, built for and tested on a Samsung Galaxy Watch4 and a Google Pixel 8 Pro.

## Screenshots

| Counter | Progress | Speed | Punch mix |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/phone-counter.png" width="200" alt="Phone counter with today's punch total and latest practice"> | <img src="docs/screenshots/phone-progress.png" width="200" alt="Phone progress screen with daily punch volume over 28 days"> | <img src="docs/screenshots/phone-speed.png" width="200" alt="Phone chart of average estimated speed with change from the previous period"> | <img src="docs/screenshots/phone-mix.png" width="200" alt="Phone breakdown of punches by type"> |

| Watch home | Guard calibration | Live practice |
| :---: | :---: | :---: |
| <img src="docs/screenshots/watch-home.png" width="200" alt="Watch home screen with Practice and Debug buttons"> | <img src="docs/screenshots/watch-calibrate.png" width="200" alt="Watch asking the boxer to hold their guard for three seconds"> | <img src="docs/screenshots/watch-practice.png" width="200" alt="Watch practice screen with live punch count, type and speed"> |

Screenshots come from an Android emulator. The phone screens show made-up demo data. The watch app ran at the Galaxy Watch4's 450×450 resolution with simulated motion, and the images are cropped to a circle.

## What it does

**On the watch**

- Calibrates to your guard for each wrist: hold still for three seconds, then throw one straight punch.
- Counts punches live and shows the last punch type, estimated speed and whether you are back in guard.
- Supports orthodox and southpaw stances, so punches are labelled lead or rear correctly.
- Queues punches while the phone is out of reach and sends them again later.
- Records raw accelerometer and gyroscope data to CSV for tuning the detector.

**On the phone**

- Mirrors calibration steps and the live practice count in large type, since a watch is hard to read in guard.
- Shows today's total, with manual add and undo for punches the watch did not measure.
- Charts daily volume, average speed and punch mix over 7 or 28 days, filtered by wrist and punch type.
- Compares your speed with your previous period and with averages from published boxing studies.
- Adjusts detector thresholds and sends them to the watch.

## How it works

```mermaid
flowchart LR
    S[Watch accelerometer<br>and gyroscope] --> D[punch_core<br>detect and classify]
    D --> W[Watch practice screen]
    D -->|Wear OS Data Layer| P[Phone app]
    P --> F[(Local files)]
    F --> C[Counter and charts]
```

Detection runs on the watch, and training data is stored on your own devices. The apps have no account or cloud service.

| Path | Contents |
| --- | --- |
| [`packages/punch_core`](packages/punch_core) | Pure Dart detector, classifier, calibration, shared protocol and CSV replay tool |
| [`watch_app`](watch_app) | Wear OS app in Flutter, with Kotlin for sensors and messaging |
| [`phone_app`](phone_app) | Android companion in Flutter, with Kotlin for messaging and storage |

## Getting started

You need Flutter 3.35.7 (Dart 3.9.2), JDK 17, the Android SDK, a Wear OS 3 or later watch, and an Android phone paired with it.

```sh
git clone https://github.com/wazabanda/punch_tracker.git
cd punch_tracker

(cd watch_app && flutter pub get && flutter build apk --debug --target-platform android-arm,android-arm64)
(cd phone_app && flutter pub get && flutter build apk --debug --target-platform android-arm64)

adb devices -l
adb -s WATCH_SERIAL install -r watch_app/build/app/outputs/flutter-apk/app-debug.apk
adb -s PHONE_SERIAL install -r phone_app/build/app/outputs/flutter-apk/app-debug.apk
```

Build both apps on the same machine. They must share a signing key or the watch and phone cannot talk to each other.

Then open the app on both devices, tap **Practice** on the watch, calibrate, and tap **Start**. The [setup and technical guide](docs/GUIDE.md) covers connecting the watch over Wi-Fi, recording, exporting and replaying data.

### Run the tests

```sh
(cd packages/punch_core && dart pub get && dart analyze && dart test)
(cd watch_app && flutter pub get && flutter analyze && flutter test)
(cd phone_app && flutter pub get && flutter analyze && flutter test)
```

## Accuracy and limits

- **Speed is an estimate** from a wrist sensor, and is least reliable for hooks and uppercuts.
- **Punch labels are not yet validated.** The rules pass synthetic tests, but in an early hardware test all seven punches were counted and labelled "unknown". Labelled recordings are still needed for tuning.
- **Hard punches can exceed the sensor's range.** The Watch4 reported ±8 g, so the app flags readings that may be clipped.
- **Only the wrist wearing the watch is measured.**
- **The watch app must stay open.** Screen-off tracking is not supported yet.

## Roadmap

- [x] Watch sensor recorder
- [x] Punch detection, calibration and live practice
- [x] Phone companion, live mirrors and basic progress charts
- [ ] Timed rounds with rest intervals and vibration cues
- [ ] Session summaries, fatigue trends and full data export
- [ ] Offline analysis and a trained punch classifier

## AI disclosure

This project was developed with substantial help from AI coding agents, including Anthropic's Claude Code. AI was used for code, tests and documentation, including this README and its screenshots. The maintainer sets the direction and tests on real hardware.

The apps themselves do not use AI. Punch detection uses hand-written rules, and no training data is sent to an AI service. AI-assisted code can contain mistakes, so review it before relying on it. [AGENTS.md](AGENTS.md) holds the working notes shared with the coding agents.

Punch Tracker is a training aid, not a medical or safety device.
