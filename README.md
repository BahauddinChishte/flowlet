# Flowlet

A free, open-source focus timer for macOS. No account, no network, no tracking.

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

Launch at login, metronome, session history views, iOS and Windows companions.

MIT licensed.
