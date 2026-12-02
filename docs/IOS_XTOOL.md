# iOS without Xcode on your machine: build in CI, install with xtool

You can put Kālacakra on your iPhone from **Linux, Windows (WSL) or macOS** without opening Xcode, and with a free
Apple ID.

| Step | Where | Tool |
|---|---|---|
| 1. Compile the Flutter app into an unsigned `.ipa` | GitHub Actions, on a macOS runner (`.github/workflows/ios.yml`) | Flutter + Xcode (on the runner) |
| 2. Sign it with your Apple ID and install it on the phone | Your computer, with the iPhone on USB | [xtool](https://github.com/xtool-org/xtool) |

## Why the build runs in CI and not in xtool

`xtool dev` builds **SwiftPM** packages (`Package.swift` + `xtool.yml`). A Flutter app is not a SwiftPM package: its
iOS build compiles Dart ahead-of-time and links `Flutter.framework` through the Flutter tool, and the Flutter tool
drives `xcodebuild`. No supported way exists to produce a Flutter iOS binary without Xcode, so step 1 runs on a free
GitHub macOS runner. Everything after the compile happens on your side through xtool: talking to Apple Developer
Services, creating the certificate and provisioning profile, code signing, and installing over USB. Normally all of
that needs a Mac.

## Step 1: get the unsigned IPA

- **From a release:** every `v*` tag attaches `Kalachakra-unsigned.ipa` to the GitHub release.
- **On demand:** GitHub → *Actions* → **iOS · unsigned IPA** → *Run workflow*. When it finishes, download the
  `Kalachakra-ios-unsigned` artifact (a zip containing the `.ipa`).

The workflow checks that `Metadata.appintents` is inside the bundle. Siri and the Shortcuts app read that file to
list Kālacakra's actions.

## Step 2: install xtool (once)

Follow the official guide for your OS:
[Linux/Windows](https://xtool.sh/documentation/xtooldocs/installation-linux) ·
[macOS](https://xtool.sh/documentation/xtooldocs/installation-macos). On Linux you also need `usbmuxd`, so that the
phone shows up over USB.

```bash
xtool setup          # sign in with your Apple ID (a free account works)
xtool auth status    # check
```

## Step 3: install on the phone

```bash
# iPhone on USB, unlocked, "Trust this computer" accepted
xtool devices                              # your phone should be listed
xtool install Kalachakra-unsigned.ipa      # signs with your Apple ID's team, then installs
```

The first time, iOS refuses to open an app from an untrusted developer. Go to **Settings → General → VPN & Device
Management**, tap your Apple ID, then **Trust**. On iOS 16 and later, also turn on **Settings → Privacy & Security →
Developer Mode** (the phone restarts).

## Limits of a free Apple ID

- **The app stops opening after 7 days.** Run `xtool install …` again. Your data stays, because it lives in the app's
  Documents folder and survives a reinstall with the same bundle id.
- You can have at most 3 sideloaded apps at once.
- Kālacakra deliberately needs **no** App Groups, push notifications or other paid-only entitlements, so everything in
  phase 1 works with free signing: local notifications and their actions, Siri, Shortcuts, quick actions, and deep
  links. Time-sensitive delivery (which breaks through Focus) needs a paid account. Without one, measure alerts
  arrive as ordinary notifications.
- A paid developer account ($99/year) gives 1-year signing and TestFlight. Phase 5 of the plan adds a signed CI lane.

## What you get on iOS

- **Notifications:** at the measure, an alert with **+10 min**, **Back to previous**, **Switch…** and **Stop**.
  Long-press or swipe down on it to see the buttons. With *Remind me when stopped* on, a reminder comes with
  **Resume previous** and **Switch…**.
- **Siri & Shortcuts:** in the Shortcuts app, open **Kālacakra** to see these actions:
  - *Switch activity* (pick from your activities, recent ones first)
  - *Stop the thread*
  - *Back to previous activity*
  - *What am I doing* (returns the title, so you can use it in automations)
  - *Open the switcher*

  They run **without opening the app**. Siri phrases work out of the box, for example "Switch in Kālacakra" or "Stop
  Kālacakra". You can put them on the Action button, Back Tap, Control Center (iOS 18), or automations such as
  arriving at the gym or connecting to CarPlay.
- **Home-screen quick actions** (long-press the icon): Switch…, your two most recent activities, and Stop.
- **Deep links:** `kalachakra://start/<activityId>`, `kalachakra://stop`, `kalachakra://previous`,
  `kalachakra://switch`. These work from Shortcuts' "Open URL" action, NFC tags and widgets.

## Building locally on a Mac instead

```bash
flutter build ios --release --no-codesign
mkdir -p Payload && cp -R build/ios/iphoneos/Runner.app Payload/ && zip -qry Kalachakra-unsigned.ipa Payload
xtool install Kalachakra-unsigned.ipa      # or: flutter run --release, with Xcode signing configured
```
