# Task Boss

A lightweight, native macOS menu bar app built with **Swift 6, SwiftUI, and AppKit** (zero external dependencies) that keeps you intentional whenever you sit down at your Mac.

## Features

- **Configurable Wake Prompts**: Automatically brings up a full-screen, frosted-glass task prompt on:
  - Screen wake (display off → on)
  - Laptop lid open / system wake
  - Screen unlock / login
  - App launch (with optional Launch at Login)
  - Built-in cooldown debouncing prevents duplicate prompts when multiple wake events fire together.
- **Click-Past-Able Full-Screen Focus Card**: Fills the display so you can't miss it, while staying non-blocking — click anywhere outside the card, press `Esc`, click **Skip**, or switch apps anytime.
- **Markdown-Backed Task List**: Reads and updates standard GitHub-Flavored Markdown checkboxes (`- [ ]` / `- [x]`) in a plain `.md` file (default: `~/Documents/task-boss-tasks.md`), preserving headings, notes, and indentation losslessly and live-reloading external edits from other apps.
- **Quick-Add & Flexible Timers**: Add new tasks right from the wake prompt or menu bar, and choose **15 / 25 / 45 / 60 min** presets or any custom duration.
- **Live Menu Bar Countdown**: Displays your active task and a jitter-free monospaced countdown directly in the macOS menu bar. Click it to check off tasks, pause/resume, snooze, or open your Markdown file.
- **Early Check-Off Flow**: Checking off your active task from the menu bar stops the timer and immediately opens the full-screen prompt to pick your next task.
- **Big "Time's Up" Overlay & Gentle Chime**: Shows a full-screen notification with **Mark Done & Pick Next**, **Snooze 10 min**, **Snooze 30 min**, and **Switch Task**, accompanied by a soft synthesized harmonic chime that automatically silences when macOS **Do Not Disturb / Focus** is active.

## Architecture

- `Sources/TaskBossCore/` — Pure, dependency-injected domain library (`MarkdownTaskDocument`, `MarkdownTaskStore`, `TimerEngine`, `WakeEventMonitor`, `FocusModeDetector`, `ChimePlayer`, `AppSettings`, `LaunchAtLoginManager`).
- `Sources/TaskBossApp/` — Native AppKit + SwiftUI menu bar status item, popover, full-screen `OverlayWindowController`, and settings UI.
- `Tests/TaskBossCoreTests/` — Deterministic XCTest suite with injectable clocks, isolated `UserDefaults`, and temporary Markdown files.

## Build, Test & Deploy

```bash
# Run the full test suite
make test

# Build release Task Boss.app bundle in dist/
make app

# Create distributable DMG + ZIP with SHA-256 checksums
make package

# Install to /Applications/Task Boss.app
make install

# Run directly from dist/
make run
```

To sign with your own Developer ID certificate:
```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" make package
```
