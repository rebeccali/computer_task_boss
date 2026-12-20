import AppKit
import Combine
import SwiftUI
import TaskBossCore

/// Coordinates the menu bar status item, popover, full-screen task/time-up overlays,
/// wake triggers, Markdown task store, persistent activity store, timer engine, and gentle chime playback.
@MainActor
final class AppCoordinator: NSObject {
    let settings: AppSettings
    let taskStore: MarkdownTaskStore
    let persistentStore: PersistentTaskStore
    let timerEngine: TimerEngine
    let wakeMonitor: WakeEventMonitor
    let focusDetector: SystemFocusModeDetector
    let chimePlayer: ChimePlayer
    let launchAtLogin: LaunchAtLoginManager
    let updateMonitor: UpdateMonitor
    let weeklyNoteStore: WeeklyNoteStore

    private let overlayController = OverlayWindowController()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var pendingWakePresentation: DispatchWorkItem?
    private let dailyResetSchedule = DailyResetSchedule(hour: 4)
    private var dailyClearTimer: Timer?
    private var dailyClearObservers: [NSObjectProtocol] = []
    private var updateCheckTimer: Timer?

    // Cached menu bar icons and last rendered snapshot to avoid redundant 2Hz AppKit redraws
    private let idleIcon = NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: "Task Boss")
    private let runningIcon = NSImage(systemSymbolName: "timer", accessibilityDescription: "Active Timer")
    private let pausedIcon = NSImage(systemSymbolName: "pause.circle", accessibilityDescription: "Paused Timer")
    private let expiredIcon = NSImage(systemSymbolName: "bell.badge.fill", accessibilityDescription: "Time's Up")
    private var lastMenuBarSignature: String = ""

    override init() {
        self.settings = AppSettings()
        self.taskStore = MarkdownTaskStore(fileURL: settings.markdownFileURL)
        self.persistentStore = PersistentTaskStore(persistentTasks: settings.trackedActivities)
        self.timerEngine = TimerEngine()
        self.wakeMonitor = WakeEventMonitor(settings: settings)
        self.focusDetector = SystemFocusModeDetector()
        self.chimePlayer = ChimePlayer(focusDetector: focusDetector)
        self.launchAtLogin = LaunchAtLoginManager()
        self.updateMonitor = UpdateMonitor(current: AppBuildInfo(infoDictionary: Bundle.main.infoDictionary))
        self.weeklyNoteStore = WeeklyNoteStore(template: settings.weeklyNotePathTemplate)
        super.init()
    }

    func start() {
        setupStatusBarItem()
        setupPopover()
        bindState()
        setupWakeMonitoring()
        setupDailyClear()
        setupUpdateChecks()

        if settings.triggerOnAppLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self else { return }
                self.wakeMonitor.handleEvent(.appLaunch)
            }
        }
    }

    func shutdown() {
        pendingWakePresentation?.cancel()
        pendingWakePresentation = nil
        wakeMonitor.stop()
        dailyClearTimer?.invalidate()
        dailyClearTimer = nil
        updateCheckTimer?.invalidate()
        updateCheckTimer = nil
        dailyClearObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        dailyClearObservers.removeAll()
        chimePlayer.stop()
        timerEngine.stop() // Flushes any active tracked activity segment to disk
        overlayController.close()
    }

    // MARK: - Status Bar & Popover

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        }
        statusItem = item
        updateMenuBarAppearance()
    }

    private func setupPopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(
                taskStore: taskStore,
                persistentStore: persistentStore,
                timerEngine: timerEngine,
                settings: settings,
                updateMonitor: updateMonitor,
                onToggleTask: { [weak self] task in
                    self?.handleToggleTaskFromPopover(task)
                },
                onDeleteTask: { [weak self] task in
                    self?.deleteTask(task)
                },
                onClearTasks: { [weak self] in
                    self?.clearAllTasks()
                },
                onStartTask: { [weak self] task, minutes in
                    guard let self else { return }
                    self.popover.performClose(nil)
                    // Keep the running/paused countdown and just switch tasks; start fresh only when there's none.
                    if !self.timerEngine.switchTask(taskID: task.id, taskTitle: task.title) {
                        self.startTask(task, durationMinutes: minutes)
                    }
                },
                onOpenFullPrompt: { [weak self] in
                    self?.popover.performClose(nil)
                    self?.showTaskPrompt(
                        badge: "Task Boss",
                        subtitle: "Pick a task and set your focus timer."
                    )
                },
                onOpenMarkdownFile: { [weak self] in
                    guard let self else { return }
                    self.popover.performClose(nil)
                    NSWorkspace.shared.open(self.settings.markdownFileURL)
                },
                onOpenSettings: { [weak self] in
                    self?.popover.performClose(nil)
                    self?.showSettingsWindow()
                },
                onRestartForUpdate: { [weak self] in
                    self?.popover.performClose(nil)
                    self?.restartIntoPendingUpdate()
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
        )
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            if overlayController.isVisible {
                chimePlayer.stop()
                overlayController.close()
            }
            taskStore.load()
            updateMonitor.refresh()
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func bindState() {
        timerEngine.onActiveSegmentFinished = { [weak self] taskID, startedAt, endedAt in
            self?.persistentStore.recordSession(taskID: taskID, startedAt: startedAt, endedAt: endedAt)
        }

        timerEngine.onExpired = { [weak self] taskID, taskTitle in
            self?.handleTimerExpired(taskID: taskID, taskTitle: taskTitle)
        }

        timerEngine.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateMenuBarAppearance()
            }
            .store(in: &cancellables)

        timerEngine.$remainingSeconds
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateMenuBarAppearance()
            }
            .store(in: &cancellables)

        settings.$trackedActivities
            .removeDuplicates()
            .sink { [weak self] activities in
                guard let self else { return }
                if let id = self.timerEngine.state.activeTaskID, self.persistentStore.isPersistentTaskID(id) {
                    if let activity = activities.first(where: { $0.id == id && $0.isTracked }) {
                        self.timerEngine.renameActiveTask(to: activity.title)
                    } else {
                        self.timerEngine.stop()
                        self.chimePlayer.stop()
                        if self.overlayController.activeMode == .timeUp {
                            self.overlayController.close()
                        }
                    }
                }
                self.persistentStore.updateActivities(activities)
            }
            .store(in: &cancellables)

        settings.$showTaskNameInMenuBar
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateMenuBarAppearance()
            }
            .store(in: &cancellables)
    }

    private func setupWakeMonitoring() {
        wakeMonitor.onTrigger = { [weak self] kind in
            guard let self else { return }
            self.handleWakeTrigger(kind)
        }
        wakeMonitor.start()
    }

    private func handleWakeTrigger(_ kind: WakeTriggerKind) {
        pendingWakePresentation?.cancel()

        // Run the 4 AM clear before any prompt so a morning wake shows a fresh list.
        runDailyClearIfDue()

        // Always sync wall-clock timer first so an expired timer shows Time's Up instead of being clobbered.
        timerEngine.tick()

        if timerEngine.state.isExpired || overlayController.activeMode == .timeUp {
            return
        }

        if timerEngine.state.isActiveOrPaused && !settings.promptWhenTimerRunning {
            return
        }

        let badge: String
        switch kind {
        case .screenWake: badge = "Screen Awake"
        case .systemWake: badge = "Welcome Back"
        case .screenUnlock: badge = "Session Unlocked"
        case .appLaunch: badge = "Task Boss"
        }

        // Delay briefly after display/system wake so macOS finishes external monitor reconfiguration
        let delay: TimeInterval = (kind == .screenWake || kind == .systemWake) ? 0.45 : 0.0
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.timerEngine.tick()
                if self.timerEngine.state.isExpired || self.overlayController.activeMode == .timeUp {
                    return
                }
                self.showTaskPrompt(
                    badge: badge,
                    subtitle: "Choose a task and set a timer to start your session."
                )
            }
        }
        pendingWakePresentation = work
        if delay > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        } else {
            work.perform()
        }
    }

    /// 0 gives a timer-only label; see AppSettings.showTaskNameInMenuBar.
    private var menuBarTaskCharacters: Int {
        settings.showTaskNameInMenuBar ? 26 : 0
    }

    private func updateMenuBarAppearance() {
        guard let button = statusItem?.button else { return }

        let signature: String
        let icon: NSImage?
        let imagePosition: NSControl.ImagePosition
        let title: String
        let tooltip: String

        switch timerEngine.state {
        case .idle:
            signature = "idle"
            icon = idleIcon
            imagePosition = .imageOnly
            title = ""
            tooltip = "Task Boss — Click to view tasks"

        case .running(_, let taskTitle, _, _):
            let label = TimerFormatter.menuBarLabel(
                taskTitle: taskTitle,
                remainingSeconds: timerEngine.remainingSeconds,
                isPaused: false,
                maxTaskCharacters: menuBarTaskCharacters
            )
            signature = "running|\(label)|\(taskTitle)"
            icon = runningIcon
            imagePosition = .imageLeading
            title = " \(label)"
            tooltip = "Focusing on: \(taskTitle)"

        case .paused(_, let taskTitle, _, _):
            let label = TimerFormatter.menuBarLabel(
                taskTitle: taskTitle,
                remainingSeconds: timerEngine.remainingSeconds,
                isPaused: true,
                maxTaskCharacters: menuBarTaskCharacters
            )
            signature = "paused|\(label)|\(taskTitle)"
            icon = pausedIcon
            imagePosition = .imageLeading
            title = " \(label)"
            tooltip = "Paused: \(taskTitle)"

        case .expired(_, let taskTitle, _):
            title = settings.showTaskNameInMenuBar ? " Time's Up!" : ""
            signature = "expired|\(taskTitle)|\(title)"
            icon = expiredIcon
            imagePosition = title.isEmpty ? .imageOnly : .imageLeading
            tooltip = "Time's up for: \(taskTitle)"
        }

        guard signature != lastMenuBarSignature else { return }
        lastMenuBarSignature = signature

        button.image = icon
        button.imagePosition = imagePosition
        button.title = title
        button.toolTip = tooltip
    }

    // MARK: - Task & Timer Actions

    private func startTask(_ task: TaskItem, durationMinutes: Int) {
        pendingWakePresentation?.cancel()
        chimePlayer.stop()
        overlayController.close()
        timerEngine.start(task: task, durationMinutes: durationMinutes)
    }

    private func isTaskCurrentlyActive(_ task: TaskItem) -> Bool {
        guard let activeID = timerEngine.state.activeTaskID else { return false }
        if task.id == activeID && task.title == timerEngine.state.activeTaskTitle {
            return true
        }
        if let reconciled = taskStore.reconcileTask(id: activeID, fallbackTitle: timerEngine.state.activeTaskTitle) {
            return reconciled.id == task.id
        }
        return false
    }

    private func handleToggleTaskFromPopover(_ task: TaskItem) {
        guard !task.isPersistent else { return }
        let wasActive = isTaskCurrentlyActive(task)
        let newCompleted = taskStore.toggleTask(task)

        // When checking off the active task, stop the timer and prompt full-screen for the next task.
        if wasActive && newCompleted == true {
            chimePlayer.stop()
            timerEngine.stop()
            popover.performClose(nil)
            showTaskPrompt(
                badge: "Task Completed",
                subtitle: "Finished \"\(task.title)\" — pick your next task and timer."
            )
        }
    }

    /// Checks a task off (or back on) from the full-screen prompt. The prompt is already open,
    /// so checking off the running task just stops its timer instead of re-showing the prompt.
    private func handleToggleTaskFromPrompt(_ task: TaskItem) {
        guard !task.isPersistent else { return }
        let wasActive = isTaskCurrentlyActive(task)
        if taskStore.toggleTask(task) == true && wasActive {
            chimePlayer.stop()
            timerEngine.stop()
        }
    }

    /// Deletes a Markdown task line outright (not just checking it off). Stops the timer if it was the active task.
    private func deleteTask(_ task: TaskItem) {
        guard !task.isPersistent else { return }
        let wasActive = isTaskCurrentlyActive(task)
        if taskStore.deleteTask(task) && wasActive {
            chimePlayer.stop()
            timerEngine.stop()
        }
    }

    /// Removes every Markdown task. Tracked activities and their hour log stay.
    /// A timer running on a Markdown task is stopped, since its task no longer exists.
    private func clearAllTasks() {
        if let activeID = timerEngine.state.activeTaskID, !persistentStore.isPersistentTaskID(activeID) {
            chimePlayer.stop()
            timerEngine.stop()
            if overlayController.activeMode == .timeUp {
                overlayController.close()
            }
        }
        taskStore.clearAllTasks()
        settings.lastTaskClearDate = Date()
    }

    // MARK: - Daily 4 AM Clear

    // MARK: - Updates

    /// CI stages new builds instead of relaunching the app; check for one every minute.
    private func setupUpdateChecks() {
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateMonitor.refresh()
            }
        }
        timer.tolerance = 15
        RunLoop.main.add(timer, forMode: .common)
        updateCheckTimer = timer
    }

    /// Hands off to a helper that waits for this process to exit, installs the staged build, and reopens it.
    private func restartIntoPendingUpdate() {
        updateMonitor.refresh()
        guard updateMonitor.pendingUpdate != nil else { return }
        let process = updateMonitor.makeInstallProcess(
            waitForPID: ProcessInfo.processInfo.processIdentifier,
            installedAppURL: Bundle.main.bundleURL
        )
        do {
            try process.run()
        } catch {
            NSLog("Task Boss: could not start update install: \(error.localizedDescription)")
            return
        }
        NSApp.terminate(nil)
    }

    private func setupDailyClear() {
        let center = NSWorkspace.shared.notificationCenter
        dailyClearObservers.append(center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.runDailyClearIfDue()
                self?.scheduleNextDailyClear()
            }
        })

        // Turning auto-clear back on starts counting from now instead of wiping right away.
        settings.$autoClearTasksDaily
            .dropFirst()
            .removeDuplicates()
            .filter { $0 }
            .sink { [weak self] _ in
                self?.settings.lastTaskClearDate = Date()
            }
            .store(in: &cancellables)

        runDailyClearIfDue()
        scheduleNextDailyClear()
    }

    private func runDailyClearIfDue() {
        let now = Date()
        guard settings.autoClearTasksDaily, settings.lastTaskClearDate != nil else {
            // First run, or auto-clear off: mark "accounted for up to now" so nothing is wiped retroactively.
            settings.lastTaskClearDate = now
            return
        }
        if dailyResetSchedule.isResetDue(lastReset: settings.lastTaskClearDate, now: now) {
            clearAllTasks()
        }
    }

    private func scheduleNextDailyClear() {
        dailyClearTimer?.invalidate()
        // Fire a second after the boundary so the check sees it as passed.
        let fireDate = dailyResetSchedule.nextBoundary(after: Date()).addingTimeInterval(1)
        let timer = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.runDailyClearIfDue()
                self?.scheduleNextDailyClear()
            }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        dailyClearTimer = timer
    }

    private func handleTimerExpired(taskID: String, taskTitle: String) {
        pendingWakePresentation?.cancel()
        let dndActive = focusDetector.isDoNotDisturbActive()
        let mutedByDND = settings.playChimeOnTimeUp && settings.respectDoNotDisturb && dndActive

        chimePlayer.playIfAllowed(
            playEnabled: settings.playChimeOnTimeUp,
            respectDoNotDisturb: settings.respectDoNotDisturb,
            volume: settings.chimeVolume
        )

        showTimeUpOverlay(taskID: taskID, taskTitle: taskTitle, chimeMutedByDND: mutedByDND)
    }

    // MARK: - Full-Screen Overlays

    // MARK: - Morning Weekly-Note Prompt

    /// Re-reads the weekly note for the current 4 AM-based day.
    private func reloadWeeklyNote() {
        guard settings.weeklyNoteEnabled else { return }
        weeklyNoteStore.template = settings.weeklyNotePathTemplate
        weeklyNoteStore.load(for: dailyResetSchedule.logicalDay(of: Date()))
    }

    /// On the first prompt of the day, adds the suggested weekly-note tasks to the list.
    /// Returns the number added, or nil when this isn't the morning prompt.
    private func runMorningPromptIfDue() -> Int? {
        let now = Date()
        guard settings.weeklyNoteEnabled,
              dailyResetSchedule.isFirstPromptOfDay(lastShown: settings.lastMorningPromptDate, now: now)
        else { return nil }
        settings.lastMorningPromptDate = now

        taskStore.load()
        let suggestions = WeeklyTaskSuggester.suggest(
            from: weeklyNoteStore.tasks,
            excluding: taskStore.tasks.map(\.title),
            count: max(0, settings.morningSuggestionCount),
            today: dailyResetSchedule.logicalDay(of: now)
        )
        var added = 0
        for suggestion in suggestions where taskStore.addTask(title: suggestion.title) != nil {
            added += 1
        }
        return added
    }

    private func openWeeklyNote() {
        guard let url = weeklyNoteStore.noteURL else { return }
        overlayController.close()
        // Prefer Obsidian when the note is inside a vault; fall back to the default Markdown app.
        if let obsidianURL = Self.obsidianURL(for: url), NSWorkspace.shared.urlForApplication(toOpen: obsidianURL) != nil {
            NSWorkspace.shared.open(obsidianURL)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    private static func obsidianURL(for fileURL: URL) -> URL? {
        var components = URLComponents()
        components.scheme = "obsidian"
        components.host = "open"
        components.queryItems = [URLQueryItem(name: "path", value: fileURL.path)]
        return components.url
    }

    /// - Parameter forceMorning: show the morning layout without adding tasks (Settings preview).
    func showTaskPrompt(badge: String, subtitle: String, forceMorning: Bool = false) {
        if popover.isShown {
            popover.performClose(nil)
        }
        reloadWeeklyNote()
        let morningAdded = forceMorning ? nil : runMorningPromptIfDue()
        let isMorning = forceMorning || morningAdded != nil
        let headerBadge = morningAdded != nil ? "Good Morning" : badge
        let headerSubtitle: String
        if let added = morningAdded {
            if added > 0 {
                headerSubtitle = "Added \(added) task\(added == 1 ? "" : "s") from your weekly note. Pull in more on the right."
            } else if weeklyNoteStore.lastError != nil {
                headerSubtitle = "Couldn't find this week's note. Check its path in Settings."
            } else {
                headerSubtitle = "Pick from this week's note on the right."
            }
        } else {
            headerSubtitle = subtitle
        }
        overlayController.show(
            mode: .taskPrompt,
            closeOnResignActive: true,
            content: { [weak self] in
                guard let self else { return AnyView(EmptyView()) }
                return AnyView(
                    TaskPromptView(
                        taskStore: self.taskStore,
                        persistentStore: self.persistentStore,
                        timerEngine: self.timerEngine,
                        settings: self.settings,
                        weeklyNoteStore: self.weeklyNoteStore,
                        isMorning: isMorning,
                        headerBadge: headerBadge,
                        subtitle: headerSubtitle,
                        onStartTask: { [weak self] task, minutes in
                            self?.startTask(task, durationMinutes: minutes)
                        },
                        onToggleTask: { [weak self] task in
                            self?.handleToggleTaskFromPrompt(task)
                        },
                        onDeleteTask: { [weak self] task in
                            self?.deleteTask(task)
                        },
                        onClearTasks: { [weak self] in
                            self?.clearAllTasks()
                        },
                        onOpenWeeklyNote: { [weak self] in
                            self?.openWeeklyNote()
                        },
                        onDismiss: { [weak self] in
                            self?.overlayController.close()
                        }
                    )
                )
            },
            onDismiss: { [weak self] in
                self?.overlayController.close()
            }
        )
    }

    private func showTimeUpOverlay(taskID: String, taskTitle: String, chimeMutedByDND: Bool) {
        if popover.isShown {
            popover.performClose(nil)
        }
        let isPersistent = persistentStore.isPersistentTaskID(taskID)
        let summary: String? = isPersistent ? persistentStore.formattedPast7Days(for: taskID) : nil

        overlayController.show(
            mode: .timeUp,
            closeOnResignActive: false,
            content: { [weak self] in
                guard let self else { return AnyView(EmptyView()) }
                return AnyView(
                    TimeUpOverlayView(
                        taskTitle: taskTitle,
                        isPersistentTask: isPersistent,
                        past7DaysSummary: summary,
                        chimeMutedByDND: chimeMutedByDND,
                        onMarkDone: { [weak self] in
                            guard let self else { return }
                            self.chimePlayer.stop()
                            self.taskStore.markCompleted(taskID: taskID, fallbackTitle: taskTitle)
                            self.timerEngine.stop()
                            self.showTaskPrompt(
                                badge: "Task Completed",
                                subtitle: "Finished \"\(taskTitle)\" — pick your next task and timer."
                            )
                        },
                        onSnooze: { [weak self] minutes in
                            guard let self else { return }
                            self.chimePlayer.stop()
                            self.overlayController.close()
                            self.timerEngine.snooze(minutes: minutes)
                        },
                        onSwitchTask: { [weak self] in
                            guard let self else { return }
                            self.chimePlayer.stop()
                            self.timerEngine.stop()
                            self.showTaskPrompt(
                                badge: "Switch Task",
                                subtitle: "Pick your next focus task and timer."
                            )
                        },
                        onDismiss: { [weak self] in
                            self?.chimePlayer.stop()
                            self?.overlayController.close()
                        }
                    )
                )
            },
            onDismiss: { [weak self] in
                self?.chimePlayer.stop()
                self?.overlayController.close()
            }
        )
    }

    // MARK: - Settings Window

    private func showSettingsWindow() {
        if let existing = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let settingsView = SettingsView(
            settings: settings,
            taskStore: taskStore,
            launchAtLogin: launchAtLogin,
            onTestChime: { [weak self] in
                guard let self else { return }
                self.chimePlayer.playPreview(volume: self.settings.chimeVolume)
            },
            onTestPrompt: { [weak self] in
                self?.showTaskPrompt(
                    badge: "Preview",
                    subtitle: "Choose a task and set a timer to start your session."
                )
            },
            onTestMorningPrompt: { [weak self] in
                self?.showTaskPrompt(
                    badge: "Preview",
                    subtitle: "This is the first-of-the-day prompt. Nothing was added to your list.",
                    forceMorning: true
                )
            },
            focusStatusProvider: { [weak self] in
                self?.focusDetector.focusStatus() ?? .inactive
            }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 640),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Task Boss Settings"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: settingsView)
        settingsWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
