# Kālacakra for Android and iOS: the plan

This is the native, cross-platform version of Kālacakra, the Upanishadic time tracker that began as a PWA in
`VighneshHarihar/Upanishadh/kalachakra`. The PWA can't wake itself once the phone closes it, so measure alerts were
unreliable there, and it can't take part in system features such as notification actions, Siri and Shortcuts, or
home-screen shortcuts. This app exists to fix both.

## Goals

1. **The thread, native.** One tap switches what you are doing, and spans never overlap. This is the same rule as
   the PWA (BU 3.7.2), ported line for line and covered by the same test cases.
2. **Notifications that do something.**
   - *Android:* an ongoing "Now" notification shows a live chronometer and progress toward the measure. Its action
     buttons are **→ recent activity**, **→ another recent** and **Stop**, and they work without opening the app.
   - *Both platforms:* a **measure alert** fires at the exact minute an activity reaches its measure, even when the
     app is closed, because it is scheduled with the OS. It has the actions **+10 min**, **→ recent** and **Stop**.
   - *Both platforms:* an optional **idle reminder** fires when the thread has been stopped for N minutes, with the
     action **→ resume last activity**.
3. **Shortcuts.**
   - *iOS Shortcuts / Siri (App Intents):* Switch to an activity (with an activity picker), Stop, and What am I
     doing. These run **without opening the app** and come with Siri phrases built in.
   - *Home-screen quick actions on both platforms (long-press the icon):* Switch…, Stop, and the two most recent
     activities.
   - *Deep links:* `kalachakra://switch`, `kalachakra://stop`, `kalachakra://start/<activityId>`.
4. **Your data stays yours.** It lives in an on-device SQLite database whose `activities`, `focuses` and `spans`
   tables match the PWA's schema column for column. You can export the thread as a `.sqlite` file or CSV, and import
   a PWA database export.
5. **Industry-standard engineering.** The code is layered and the domain logic is pure Dart, unit tested. CI runs
   analyze, tests and the APK build. Release builds are reproducible from GitHub Actions.

## Build targets

| Platform | How it is built | How it gets to the phone |
|---|---|---|
| Android | `flutter build apk` (locally or in GitHub Actions `android.yml`) | Install the APK. Each tagged release attaches it. |
| iOS | GitHub Actions `ios.yml` on a macOS runner runs `flutter build ios --release --no-codesign` and packs the result into an unsigned `.ipa` | **xtool** on Linux, Windows or macOS: `xtool install Kalachakra.ipa` signs it with your Apple ID and installs it over USB |

**Why xtool doesn't compile the iOS app itself.** xtool builds *SwiftPM* apps (`xtool dev` with `Package.swift` and
`xtool.yml`). A Flutter app's iOS build has to compile the Dart AOT snapshot and `Flutter.framework` through the
Flutter tool, and the Flutter tool needs Xcode's `xcodebuild`. No supported way exists to produce a Flutter iOS
binary without Xcode. So the compile step runs on a free GitHub macOS runner, and xtool covers everything that
normally needs a Mac on your side: Apple ID login, certificate and provisioning profile, signing, and install. See
[IOS_XTOOL.md](IOS_XTOOL.md).

## Architecture

```
lib/
  main.dart                   bootstrap: DB, notifications, quick actions, deep links, then runApp
  app.dart                    MaterialApp.router, light and dark theme
  core/                       theme tokens, time and format helpers, ids
  domain/                     PURE Dart, no Flutter imports, unit tested
    models.dart               Kosha, TimeQuality, Activity, Focus, Span, Snap
    canon.dart                five sheaths, default activities and focuses (same stable ids as the PWA)
    thread.dart               switchTo · stop · paint · moveBoundary/Start/End · split · relabel · remove · repair · gaps
    ledger.dart               where the time went: per sheath, quality, activity, focus; untracked; sleep
  data/
    database.dart             sqflite: schema (PWA-compatible), migrations
    thread_repository.dart    load/save the whole thread state transactionally; import/export
    csv.dart                  the thread as CSV
  services/
    notifications.dart        channels, the ongoing "now" notification, measure alert, idle reminder, actions
    notification_actions.dart background-isolate entry point: applies an action straight to the DB
    command.dart              one command model (switch/stop/extend/open) shared by notifications,
                              quick actions, deep links and iOS intents
    quick_actions.dart        home-screen shortcuts (dynamic: recent activities)
    platform_bridge.dart      MethodChannel to native: iOS intents tell Flutter to reload
  state/
    thread_controller.dart    Riverpod Notifier: the single source of truth for the UI; every mutation goes
                              through the pure domain, then the repository, then the side effects
  features/
    now/                      Now: current activity, live timer and measure ring, quick switch grid, stop
    switcher/                 the bottom sheet: search, recent, by sheath or focus, "it began N min ago"
    day/                      Today's thread (timeline) and the span editor (move, split, relabel, notes, remove)
    past/                     the ledger for day, week, month or year
    activities/               activities and focuses: add, edit, measure, rest, archive
    settings/                 notifications, idle reminder, theme, export/import, about
ios/Runner/
  KalachakraIntents.swift     App Intents + AppShortcutsProvider + ActivityEntity, reading and writing the same SQLite file
android/                      notification permissions, exact alarms, boot receiver (via the plugin)
```

**State flow.** UI → `ThreadController.command(cmd)` → pure `thread.dart` op → `ThreadRepository.save` (one
transaction) → side effects: reschedule notifications and refresh the quick actions. Background isolates (notification
actions) and iOS intents write the same database, then signal the UI isolate to reload: through an
`IsolateNameServer` port on Android, and through a `MethodChannel` on iOS. When the app resumes, it always reloads.

**Key packages.** `flutter_riverpod` (state), `go_router` (navigation), `sqflite` (+ `sqflite_common_ffi` in tests),
`flutter_local_notifications` + `timezone` + `flutter_timezone` (scheduled, actionable notifications),
`quick_actions` (home-screen shortcuts), `share_plus` / `file_picker` (export and import), `path_provider`, `intl`.

## Phases

| Phase | Scope | Status |
|---|---|---|
| **1. Thread core** | Domain port with tests; SQLite; Now, switcher, Today timeline and span editor, Past ledger, activities and focuses; notifications with actions; idle reminder; quick actions; deep links; iOS App Intents; CSV and SQLite export, PWA import; CI for analyze, test and APK; iOS unsigned IPA workflow; xtool guide | **this PR** |
| 2. The wheel | Vows (heat, ember, mastery), saṅkalpa, evening check-in, the five sheath levels and wholeness (port `engine.ts` with its tests), the 24-hour dial | next |
| 3. Glanceable | iOS Live Activity and Dynamic Island for the running span, home-screen widgets on both platforms, Android Quick Settings tile, Wear OS / watchOS complication | later |
| 4. Sync and Sārathi | E2E-encrypted sync, compatible with the PWA relay (AES-256-GCM, PBKDF2 600k), so phone, laptop and PWA share one thread; the AI Sārathi with the user's own key; Future (Monte Carlo branches) | later |
| 5. Store release | Play Store (AAB, signing config via secrets), TestFlight (needs a paid Apple developer account and a signing step in `ios.yml`), localisation (Sanskrit terms, Devanāgarī) | when ready |

## Quality gates

- `flutter analyze` reports no issues, with `flutter_lints` plus stricter rules in `analysis_options.yaml`.
- `flutter test` covers the domain (thread invariants ported from the PWA tests), the ledger, the repository round
  trip against real SQLite via FFI, the command mapping, and a widget smoke test.
- CI runs on every push: analyze, test, then build the APK and upload it as an artifact. The iOS workflow runs on tags
  and on demand.

## Risks and decisions

- **iOS has no ongoing notification.** The running span shows up on iOS through the measure alert, Shortcuts and,
  in phase 3, a Live Activity, which is the iOS-native equivalent.
- **Free Apple ID signing via xtool:** apps expire after 7 days, at most 3 sideloaded apps, and some entitlements
  are unavailable. The app deliberately uses no App Groups and no push entitlement, so free signing works. Re-run
  `xtool install` weekly, or use a paid account.
- **Two writers to one SQLite file** (the UI isolate plus a background action or iOS intent): writes are single,
  short transactions; readers reload on signal or resume; `repair()` is applied on load as a safety net.
- **Exact alarms on Android 12+:** the app asks for `SCHEDULE_EXACT_ALARM` and falls back to inexact scheduling if
  it's denied, with a note in Settings.
