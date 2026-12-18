# Flowlet

A free, open-source focus timer for macOS. No account, no network, no tracking.

## Install

1. Download **[Flowlet.dmg](https://github.com/BahauddinChishte/flowlet/releases/latest/download/Flowlet.dmg)** (macOS 13 or later, Apple silicon and Intel).
2. Open it and drag Flowlet into Applications.
3. Open Flowlet once. macOS says it can't check the developer: click Done, then go to System Settings,
   Privacy & Security, and click **Open Anyway**. (On macOS 13 or 14, Control-click the app and choose Open.)

Flowlet isn't notarized yet, which needs a paid Apple developer account. The code is all here, and you can
build it yourself (below); apps you build on your own Mac open without the warning. Look for the brain icon in
the menu bar: there's no Dock icon.

## Features

- **Floating block**: a small always-on-top timer you can drag anywhere (even half off-screen), show or hide
  at will. Never steals focus; sits over full-screen apps. Ring, pill or minimal style, Liquid Glass on macOS 26+.
- **Notch timer**: optional. Lives in the MacBook notch, expands on hover into a live wave view with controls.
- **Session types**: Coding, Math, Passion Project, or your own. Each has its own name, color, icon and lengths.
- **Pomodoro cycles**: focus, short break, long break, with auto-start options. The countdown follows the clock,
  so it stays accurate across sleep.
- **Distraction blocker**: Instagram and Facebook are blocked during focus by default (add your own). A few
  "allowed passes" per day let you through when you need them. Safari, Chrome, Brave, Edge, Arc, Vivaldi.
- **Focus sounds**: ticking clock, rain, night, brown noise, generated on-device. Choice of completion chimes.
- **Progress, stored locally**: daily totals, streak, per-session breakdown, CSV export. Plain JSON in
  `~/Library/Application Support/Flowlet/`.
- **Shortcuts**: ⌃⌥F show/hide, ⌃⌥Space start/pause, ⌃⌥1…9 start a session type, ⌃⌥, settings.

## Build

Requires macOS 13+ and Xcode (or Command Line Tools with Swift 5.9+).

```sh
swift test               # unit tests
swift run Flowlet        # quick run from the terminal
./scripts/build-app.sh   # builds build/Flowlet.app (universal, ad-hoc signed)
```

Open `Package.swift` in Xcode if you prefer an IDE. The app has no Dock icon: look for the brain icon in the menu bar.

## Layout

- `Sources/FlowletCore`: timer state machine, stats, domain matching (UI-free, tested)
- `Sources/Flowlet`: SwiftUI/AppKit app (floating panel, notch, menu bar, settings, blocker)

## Notes

- The site blocker reads the front browser tab via AppleScript (macOS asks permission once per browser).
  It is a nudge, not a lock. Firefox can't be scripted.
- Builds are ad-hoc signed; distributing widely needs a Developer ID certificate and notarization.

## Roadmap

Signed and notarized releases, auto-updates, more blog posts (see `website/content-plan.md`), and a cross-platform version for Windows and Linux.

## Contribute

Bug reports, ideas and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) to get set up; it takes a few minutes.

## Support the project

Flowlet is free and always will be. If it saves you a few lost mornings and you'd like to help keep it going, use the **Sponsor** button on this repository. Donations go toward an Apple Developer account, so future releases can be signed and open without a security warning.

MIT licensed.
