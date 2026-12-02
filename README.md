# Kālacakra · the thread of time, on Android and iOS

A native Flutter app that tracks your time as **one unbroken thread**. One tap switches what you are doing: whatever
was running ends at the very instant the next thing begins, so spans never overlap (*sūtra*, BU 3.7.2). Every hour
carries its sheath (body, energy, mind, intellect, bliss), its quality (good, sustaining, pleasant), and an optional
focus label.

This is the native companion of the [Kālacakra PWA](https://github.com/VighneshHarihar/Upanishadh/tree/main/kalachakra).
It exists for the things a web app cannot do: alerts that fire with the app closed, notification buttons that switch
activities, Siri and Shortcuts, and home-screen shortcuts.

<p>
<img src="docs/screens/1-now-light.png" width="200" alt="Now: the running activity with a live timer and its measure">
<img src="docs/screens/2-switcher-light.png" width="200" alt="The switcher: recent activities first, then by sheath or focus">
<img src="docs/screens/3-today-light.png" width="200" alt="Today: the day's thread as a timeline">
<img src="docs/screens/4-past-dark.png" width="200" alt="Where the time went, in the dark theme">
</p>

## Features (phase 1)

| | Android | iOS |
|---|---|---|
| Switch in one tap, "it began 10 min ago", stop and resume | ✓ | ✓ |
| **"Now" notification**: live timer, **→ recent**, **→ another**, **Stop** buttons | ✓ (ongoing) | – (phase 3: Live Activity) |
| **Measure alert** at the exact minute, with the app closed: **+10 min**, **→ previous**, **Stop** (+ **Switch…** on iOS) | ✓ | ✓ |
| **Idle reminder** when the thread has been stopped for N minutes: **Resume**, **Switch…** | ✓ | ✓ |
| **Siri & Shortcuts** (App Intents): Switch activity, Stop, Back to previous, What am I doing, Open switcher | – | ✓ |
| **Home-screen shortcuts** (long-press icon): Switch…, 2 recent activities, Stop | ✓ | ✓ |
| **Deep links** `kalachakra://start/<id>` · `stop` · `previous` · `switch` | ✓ | ✓ |
| Today's timeline: move boundaries, split, relabel, paint a forgotten block, fill untracked gaps, notes | ✓ | ✓ |
| Where the time went: day/week/month/year, by sheath, quality, focus, activity vs measure, sleep, Dhīra | ✓ | ✓ |
| Activities and focuses: measures, rest, archive | ✓ | ✓ |
| Data: SQLite on device; export `.sqlite` / CSV; **import a PWA export** | ✓ | ✓ |
| Light and dark themes, Material 3, themed (monochrome) icon | ✓ | ✓ |

The roadmap (vows and sheath levels, Live Activity and widgets, E2E sync with the PWA, the AI Sārathi, and store
releases) is in [docs/PLAN.md](docs/PLAN.md).

## Get it

- **Android:** download `Kalachakra-*.apk` from the latest release, or from the *Android · test and APK* workflow's
  artifacts.
- **iOS:** the build runs in GitHub Actions, and [xtool](https://github.com/xtool-org/xtool) signs and installs it
  from Linux, Windows or macOS with a free Apple ID. See **[docs/IOS_XTOOL.md](docs/IOS_XTOOL.md)**.

## Develop

```bash
flutter pub get
flutter test                 # domain, SQLite repository (FFI), commands, notification plan, widgets
flutter analyze
flutter run                  # a connected device or emulator
flutter build apk --release  # build/app/outputs/flutter-apk/app-release.apk
SHOTS=/tmp/shots flutter test tool/screenshots_test.dart --update-goldens   # PNGs of every screen, light + dark
```

Built with Flutter 3.50 / Dart 3.14. Android minSdk 24 and iOS 15. The App Intents need iOS 16; on iOS 15
everything else works.

## Architecture

```
lib/domain/     pure Dart, no Flutter: models, canon (defaults), thread (the invariant), ledger, commands, notice plan
lib/data/       sqflite database (PWA-compatible schema), repository (transactional mutate), settings, CSV
lib/services/   notifications (+ background-isolate actions), quick actions, native bridge, command executor
lib/state/      Riverpod: ThreadController (single source of truth), settings, switcher requests
lib/features/   now, switcher, day (timeline + span editor), past (ledger), activities, settings
ios/Runner/     KalachakraIntents.swift (App Intents on the same SQLite file), KalachakraBridge.swift, AppDelegate
```

Every way into the app (a button, a notification action, a quick action, a deep link, a Siri intent) becomes one
`Command` (`lib/domain/command.dart`). Every change to the thread is a pure function from `thread.dart`, applied
inside a single SQLite transaction that re-reads the stored spans first. That keeps the UI isolate, the background
isolate that answers notification buttons, and the iOS intents safe while they share one database. After any change,
notifications are re-planned by a pure function (`notice_plan.dart`), which is unit-tested and then rendered.

## Data

`kalachakra.db` (in the app's documents) holds `activities`, `focuses` and `spans` with the same columns as the PWA's
schema 4, plus a `meta` table (settings) and a `thread` view. *More → Export database* gives you a standalone `.sqlite`
file that opens in any SQLite tool. *Import* accepts this app's export or the PWA's, and repairs any overlapping spans
the same way the PWA's sync does.

Kālacakra measures actions, never a person's worth or the Self (MuU 1.2.12). It is not medical or psychological advice.

MIT licence.
