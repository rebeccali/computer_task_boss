# Task Boss

[![macOS CI](https://github.com/rebeccali/computer_task_boss/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/rebeccali/computer_task_boss/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![Platform: macOS 14+](https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey.svg)
![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-orange.svg)

Task Boss is a small native macOS menu bar app that keeps you intentional whenever you sit down at your Mac. Each time you wake the screen, open the lid or unlock, it asks what you're about to do, lets you pick a task from a plain Markdown file, and starts a focus timer.

It's written in Swift with SwiftUI and AppKit and has no third-party dependencies.

![The task prompt](docs/images/task-prompt.png)

## Features

- **A task prompt when you sit down.** A full-screen, frosted-glass prompt appears on screen wake, lid open, unlock, login and app launch. A short cooldown stops duplicate prompts. Press `Esc`, click outside the card or click **Skip** to get past it; use `↑`/`↓` and `Return` to pick a task.
- **Tasks in a plain Markdown file.** Tasks are GitHub-style checkboxes (`- [ ]` / `- [x]`) in a `.md` file you choose. Headings, notes and indentation are kept, and edits made in other apps show up live. Add, check off, remove or clear tasks from the prompt or the menu bar.
- **Daily reset.** Optionally clears all checkbox tasks every day at 4 AM (or on the next wake), so each day starts fresh. Headings and notes stay.
- **Focus timer.** 15 / 25 / 45 / 60 minutes or any custom length. The menu bar shows the countdown, with Pause, Stop, −10m and +10m. When time's up, a full-screen overlay offers **Mark Done & Pick Next**, **Snooze** or **Switch Task**, with a soft chime that stays quiet while Focus / Do Not Disturb is on.
- **Tracked activities.** Gaming and Browsing are included by default. Add your own activities in Settings and see how much timer time each logged over the past 7 days.
- **Morning picks from an Obsidian weekly note (optional).** If you keep a weekly note in Obsidian, the first prompt of each day can suggest a handful of its open tasks and show the rest in a sidebar. Task Boss only reads the note; it never writes to your vault.

![The menu bar dropdown with a running timer](docs/images/menu-bar.png)

![The morning prompt with weekly-note suggestions](docs/images/morning-prompt.png)

## Requirements

- macOS 14 (Sonoma) or later on an Apple silicon Mac (the build scripts target `arm64`).
- To build from source: Xcode 15 or later, or the Xcode Command Line Tools (`xcode-select --install`), for Swift 5.9+.

## Install

### Install a prebuilt release

1. Download `Task-Boss-<version>-macOS.dmg` (or the `.zip`) from the [latest release](https://github.com/rebeccali/computer_task_boss/releases/latest).
2. Open the `.dmg` and drag **Task Boss** to **Applications** (or unzip the `.zip` and move `Task Boss.app` there).
3. Open **Task Boss** from Applications. It lives in the menu bar and has no Dock icon.

Release builds aren't signed with an Apple Developer ID or notarized, so the first time you open the app macOS says it can't verify it. To allow it once:

- **macOS 15 (Sequoia) or later:** try to open the app, click **Done**, then go to **System Settings → Privacy & Security**, scroll down to the message about Task Boss and click **Open Anyway**, then confirm.
- **macOS 14 (Sonoma):** Control-click (or right-click) the app in Applications, choose **Open**, then click **Open** again.

Or remove the download quarantine flag in Terminal:

```bash
xattr -dr com.apple.quarantine "/Applications/Task Boss.app"
```

Each release lists a SHA-256 checksum for every file. To check a download:

```bash
shasum -a 256 -c Task-Boss-<version>-macOS.dmg.sha256
```

### Build from source

```bash
git clone https://github.com/rebeccali/computer_task_boss.git
cd computer_task_boss
make install
```

`make install` builds the app, checks that the new app launches and stays up, and then installs it to `/Applications/Task Boss.app` (quitting a running copy first). Open **Task Boss** from Applications or Spotlight; it lives in the menu bar and has no Dock icon.

The local build is ad-hoc signed, which is fine on the Mac that built it. To share a build with other Macs, sign it with your own Developer ID (see [Packaging](#packaging)).

## Usage

1. Click the Task Boss icon in the menu bar and open **Settings** (the gear).
2. Choose where your task file lives. The default is `~/Documents/task-boss-tasks.md`, created on first use. Any Markdown file with checkbox lines works:

   ```markdown
   # Tasks

   - [ ] Reply to the design review thread
   - [ ] Write the quarterly update
   - [x] Pay the electricity bill
   ```

3. Lock the screen or let the display sleep, then come back: the prompt appears. Pick a task, choose a length and press **Start**.
4. Turn on **Launch at Login** in Settings if you want Task Boss running all the time.

## Configuration

Everything is set from the Settings window:

| Setting | What it does | Default |
| --- | --- | --- |
| Wake events | Which events show the prompt (screen wake, system wake, unlock, app launch) | All on |
| Prompt while a timer runs | Also show the prompt on wake when a timer is already going | Off |
| Wake cooldown | Minimum gap between prompts | 8 seconds |
| Task file | Path to your Markdown task file | `~/Documents/task-boss-tasks.md` |
| Daily clear | Clear all checkbox tasks at 4 AM | On |
| Tracked activities | Add, edit, reorder, remove, restore, or toggle activities | Gaming, Browsing |
| Default timer | Length used by the play button | 25 min |
| Chime and volume | Time's-up sound, silent during Focus / Do Not Disturb | On, 55% |
| Show task name in menu bar | Show the task title next to the countdown | Off |
| Weekly note | Turn the morning picks on or off, and set the note's path | On |
| Launch at Login | Start Task Boss when you log in | Off |

### Tracked activities

In Settings, click **Add Activity…** and enter a name and an optional SF Symbol name or emoji. Use the pencil to edit an activity, the arrows to reorder it, and the switch to show or hide it in the task prompt and menu bar popover. Removing or turning off an activity stops its timer and saves any time already tracked. Renaming keeps its history. Use **Restore Activity** to bring back a removed activity with its saved hours.

### Weekly note path

The weekly note path is a template with these tokens:

- `{year}`: the year of that week's Monday
- `{quarter}`: 1 to 4, from that Monday
- `{monday}`: that Monday as `YYYY-MM-DD`

The default is `~/Documents/Obsidian/Journal/{year}-Q{quarter}/{monday}.md`. Until this week's note exists, last week's is used. If no note is found, the prompt simply has no weekly-note section.

Suggestions favor tasks that are overdue or due today (the Obsidian Tasks `📅 YYYY-MM-DD` marker), then tasks inside a `> [!NOTE]` goals callout, then tasks due this week, then the rest, rotating across the note's sections. Unchecked boxes under headings named `Dropped`, `Claude tasks` or `Summaries` are skipped.

### Where data is stored

- Your tasks: the Markdown file you chose.
- Tracked activity hours: `~/Library/Application Support/TaskBoss/activity-log.json` (30 days kept).
- Settings: the app's standard macOS user defaults (`com.taskboss.app`).

Nothing is sent over the network.

To tell whether Focus / Do Not Disturb is on, Task Boss reads macOS's Focus state. If macOS blocks that, Settings says so; granting Task Boss Full Disk Access makes the check reliable. Without it, the chime still works but may play during Focus.

## Development

```bash
make test      # run the test suite
make app       # build dist/Task Boss.app
make run       # build and open it from dist/
make install   # launch-check, then install to /Applications
make stage     # launch-check, then stage for the in-app "Update ready / Restart" button
make clean     # remove build output
```

The code is split into:

- `Sources/TaskBossCore/`: the app's logic, with injectable clocks and storage so it can be unit tested (`MarkdownTaskStore`, `TimerEngine`, `DailyResetSchedule`, `WakeEventMonitor`, `WeeklyNote`, …).
- `Sources/TaskBossApp/`: the AppKit and SwiftUI menu bar item, popover, full-screen overlays and Settings window.
- `Tests/TaskBossCoreTests/`: XCTest suite using fake clocks, isolated `UserDefaults` and temporary files.
- `scripts/`: build, test, packaging, install and screenshot scripts used by the `Makefile` and CI.

`TaskBoss --render-previews <dir>` renders the prompt variants with sample data to PNGs, without touching your real task file or settings.

### Packaging

```bash
make package   # dist/Task-Boss-<version>-macOS.zip and .dmg, with SHA-256 checksums
```

To sign with your own Developer ID certificate:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" make package
```

Set `VERSION=1.2.3` to change the version number.

### Releases

Releases are built on a Mac and uploaded with the [GitHub CLI](https://cli.github.com) (`brew install gh && gh auth login`). From an up-to-date `main`:

```bash
make release VERSION=0.1.0
```

[`scripts/publish-release.sh`](scripts/publish-release.sh) runs the tests, builds and launch-checks the app, packages the `.zip` and `.dmg`, tags the commit `v0.1.0`, pushes the tag and creates a GitHub Release with the files and their checksums. Versions with a suffix (such as `0.2.0-beta.1`) are published as pre-releases.

### Continuous integration

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) runs on every pull request and push to `main` on a GitHub-hosted macOS runner: it runs the tests, builds the app, verifies the bundle and checks that it launches. On pull requests from this repository it also posts screenshots of the prompt as a PR comment, so visual changes are easy to review.

#### Auto-deploy to your own Mac (optional)

The workflow has an optional `deploy-local` job that, after a push to `main`, builds on a [self-hosted runner](https://docs.github.com/actions/hosting-your-own-runners) labeled `taskboss-deploy` and stages the build for the in-app **Update ready / Restart** button. It's off by default. To use it in your fork, register a self-hosted runner on your Mac with that label and set the repository variable `ENABLE_SELF_HOSTED_DEPLOY` to `true`.

GitHub [recommends](https://docs.github.com/actions/hosting-your-own-runners/managing-self-hosted-runners/about-self-hosted-runners#self-hosted-runner-security) only using self-hosted runners with private repositories, because a pull request from a fork can change the workflow and run code on that machine. Use it on a private fork.

## Contributing

Bug reports, ideas and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) and the [Code of Conduct](CODE_OF_CONDUCT.md). To report a security issue, see [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE)
