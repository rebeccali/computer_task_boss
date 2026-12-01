# Task Boss

A lightweight, native macOS menu bar app built with **Swift, SwiftUI, and AppKit** (zero external dependencies) that keeps you intentional whenever you sit down at your Mac. Requires macOS 14 or later.

## Features

### Task prompt on wake
- **Shows up when you sit down**: a full-screen, frosted-glass task prompt appears on:
  - Screen wake (display off → on)
  - Laptop lid open / system wake
  - Screen unlock / login
  - App launch (with optional Launch at Login)
  - A cooldown stops duplicate prompts when several wake events fire together.
- **Easy to get past**: click anywhere outside the card, press `Esc`, click **Skip**, or switch apps.
- **Keyboard friendly**: `↑`/`↓` to pick a task, `Return` to start.

### Tasks in a plain Markdown file
- Tasks are GitHub-Flavored Markdown checkboxes (`- [ ]` / `- [x]`) in a `.md` file (default: `~/Documents/task-boss-tasks.md`). Headings, notes and indentation are kept as-is, and edits made in other apps show up live.
- **Add** a task from the prompt or the menu bar.
- **Check off** a task with the checkbox next to it, in the prompt or the menu bar. In the prompt, checked-off tasks move to a **Done** list where you can uncheck them. Checking off the task you're timing stops the timer; from the menu bar it also brings up the prompt so you can pick the next one.
- **Remove** a task outright (not just cross it off) with the trash button that appears when you hover over it, in the prompt or the menu bar.
- **Clear all tasks** with the **Clear** button (menu bar footer, or above the task list in the prompt). It asks once to confirm.
- **Daily reset at 4 AM**: every day at 4 AM local time, all tasks (open and done) are cleared so each day starts fresh. If your Mac is asleep at 4 AM, the clear happens when it wakes. Turn this off in Settings → *Clear all tasks every day at 4 AM*.
  - Clearing removes only checkbox lines. Headings and notes in the file stay.
  - The built-in Gaming and Browsing tasks and their hours are never cleared.
  - If a timer is running on a task that gets cleared or removed, the timer stops.

### Morning picks from the Obsidian weekly note

- The first prompt of each day (the day starts at 4 AM) is the **morning prompt**. It reads this week's Obsidian weekly note, adds about 5 suggested tasks to the list, and shows the note's other open tasks in a sidebar. Click one to pull it into the list.
- Suggestions favor tasks that are overdue or due today (`📅 YYYY-MM-DD`), then the week's goals callout, then tasks due this week, then the rest, rotating across the note's sections.
- Later prompts have a collapsed **From weekly note** section to pull more tasks from.
- Unchecked tasks under `Dropped`, `Claude tasks` and `Summaries` are skipped. Task Boss only reads the note; it never writes to the vault.
- The note path is set in Settings, default `~/code_stuff/notes_obsidian/ctvc/Journal/{year}-Q{quarter}/{monday}.md`. Until this week's note exists, last week's is used.

### Gaming & Browsing hours
- **Gaming** and **Browsing** are always available in the prompt and the menu bar. They can't be checked off.
- Time spent with a timer running on them is logged, and each shows its **total hours over the past 7 days**.
- The log lives at `~/Library/Application Support/TaskBoss/activity-log.json` and keeps 30 days of history. Only time the timer is running counts: pauses don't, and nothing past the timer's end is counted.

### Focus timer
- Pick **15 / 25 / 45 / 60 min** or type any custom length (up to 12 hours).
- The menu bar shows the active task and a live countdown.
- From the menu bar: **Pause/Resume**, **-10m** and **+10m** to adjust the time left, or **Stop**. (-10m never takes the timer below one minute.)
- The play button on a task in the menu bar switches the current timer to that task and keeps the time left (a paused timer resumes). If no timer is going, it starts your default length.
- **Time's up**: a full-screen overlay with **Mark Done & Pick Next**, **Snooze 10 min**, **Snooze 30 min** and **Switch Task**, plus a soft chime that stays silent while macOS **Do Not Disturb / Focus** is on.

### Settings
Open from the gear in the menu bar: which wake events show the prompt, wake cooldown, task file location, daily 4 AM clear, default timer, chime and volume, and Launch at Login.

## Architecture

- `Sources/TaskBossCore/`: tested logic with injectable clocks and storage (`MarkdownTaskDocument`, `MarkdownTaskStore`, `PersistentTaskStore`, `TimerEngine`, `DailyResetSchedule`, `WakeEventMonitor`, `FocusModeDetector`, `ChimePlayer`, `AppSettings`, `LaunchAtLoginManager`, `UpdateMonitor`).
- `Sources/TaskBossApp/`: the AppKit + SwiftUI menu bar item, popover, full-screen overlays and settings window.
- `Tests/TaskBossCoreTests/`: XCTest suite using fake clocks, isolated `UserDefaults` and temporary files.

## Build, Test & Deploy

```bash
# Run the test suite
make test

# Build the release Task Boss.app bundle in dist/
make app

# Create a distributable DMG + ZIP with SHA-256 checksums
make package

# Launch-check the build, then install to /Applications/Task Boss.app (quits the running app)
make install

# Launch-check the build and stage it for the in-app "Update ready" Restart button
make stage

# Run directly from dist/
make run
```

To sign with your own Developer ID certificate:
```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" make package
```

### CI and updates
GitHub Actions (`.github/workflows/ci.yml`) builds, tests, and launch-checks every push and pull request to `main` on macOS. When something is merged to `main`, a `deploy-local` job on a self-hosted runner (label `taskboss-deploy`) on the owner's Mac builds the app, launch-checks it, and stages it in `~/Library/Application Support/TaskBoss/PendingUpdate/`. The running app notices within a minute and shows **Update ready** with a **Restart** button at the bottom of the menu bar dropdown; Restart quits, installs the new build into place, and reopens it. If Task Boss isn't running, the job installs it directly.

The launch check (`scripts/launch-check.sh`) runs a copy of the build under a separate bundle ID for a few seconds, so it never disturbs the running app, and fails if the app crashes or exits.
