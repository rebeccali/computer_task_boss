import AppKit
import Combine
import SwiftUI
import TaskBossCore

/// Coordinates the menu bar status item, popover, full-screen task/time-up overlays,
/// wake triggers, Markdown task store, timer engine, and gentle chime playback.
@MainActor
final class AppCoordinator: NSObject {
    let settings: AppSettings
    let taskStore: MarkdownTaskStore
    let timerEngine: TimerEngine
    let wakeMonitor: WakeEventMonitor
    let focusDetector: SystemFocusModeDetector
    let chimePlayer: ChimePlayer
    let launchAtLogin: LaunchAtLoginManager

    private let overlayController = OverlayWindowController()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    override init() {
        self.settings = AppSettings()
        self.taskStore = MarkdownTaskStore(fileURL: settings.markdownFileURL)
        self.timerEngine = TimerEngine()
        self.wakeMonitor = WakeEventMonitor(settings: settings)
        self.focusDetector = SystemFocusModeDetector()
        self.chimePlayer = ChimePlayer(focusDetector: focusDetector)
        self.launchAtLogin = LaunchAtLoginManager()
        super.init()
    }

    func start() {
        setupStatusBarItem()
        setupPopover()
        bindState()
        setupWakeMonitoring()

        if settings.triggerOnAppLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self else { return }
                self.wakeMonitor.handleEvent(.appLaunch)
            }
        }
    }

    func shutdown() {
        wakeMonitor.stop()
        timerEngine.stop()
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
                timerEngine: timerEngine,
                settings: settings,
                onToggleTask: { [weak self] task in
                    self?.handleToggleTaskFromPopover(task)
                },
                onStartTask: { [weak self] task, minutes in
                    self?.popover.performClose(nil)
                    self?.startTask(task, durationMinutes: minutes)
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
            taskStore.load()
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    private func bindState() {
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
    }

    private func setupWakeMonitoring() {
        wakeMonitor.onTrigger = { [weak self] kind in
            guard let self else { return }
            if self.timerEngine.state.isActiveOrPaused && !self.settings.promptWhenTimerRunning {
                // Re-sync wall clock after sleep without interrupting active session
                self.timerEngine.tick()
                return
            }
            let badge: String
            switch kind {
            case .screenWake: badge = "Screen Awake"
            case .systemWake: badge = "Welcome Back"
            case .screenUnlock: badge = "Session Unlocked"
            case .appLaunch: badge = "Task Boss"
            }
            self.showTaskPrompt(
                badge: badge,
                subtitle: "Choose a task and set a timer to start your session."
            )
        }
        wakeMonitor.start()
    }

    private func updateMenuBarAppearance() {
        guard let button = statusItem?.button else { return }

        switch timerEngine.state {
        case .idle:
            button.image = NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: "Task Boss")
            button.imagePosition = .imageOnly
            button.title = ""
            button.toolTip = "Task Boss — Click to view tasks"

        case .running(_, let title, _, _):
            button.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "Active Timer")
            button.imagePosition = .imageLeading
            let label = TimerFormatter.menuBarLabel(
                taskTitle: title,
                remainingSeconds: timerEngine.remainingSeconds,
                isPaused: false
            )
            button.title = " \(label)"
            button.toolTip = "Focusing on: \(title)"

        case .paused(_, let title, _, _):
            button.image = NSImage(systemSymbolName: "pause.circle", accessibilityDescription: "Paused Timer")
            button.imagePosition = .imageLeading
            let label = TimerFormatter.menuBarLabel(
                taskTitle: title,
                remainingSeconds: timerEngine.remainingSeconds,
                isPaused: true
            )
            button.title = " \(label)"
            button.toolTip = "Paused: \(title)"

        case .expired(_, let title, _):
            button.image = NSImage(systemSymbolName: "bell.badge.fill", accessibilityDescription: "Time's Up")
            button.imagePosition = .imageLeading
            button.title = " Time's Up!"
            button.toolTip = "Time's up for: \(title)"
        }
    }

    // MARK: - Task & Timer Actions

    private func startTask(_ task: TaskItem, durationMinutes: Int) {
        overlayController.close()
        timerEngine.start(task: task, durationMinutes: durationMinutes)
    }

    private func handleToggleTaskFromPopover(_ task: TaskItem) {
        let wasActive = (timerEngine.state.activeTaskID == task.id)
        let newCompleted = taskStore.toggleTask(task)

        // When checking off the active task, stop the timer and prompt full-screen for the next task.
        if wasActive && newCompleted == true {
            timerEngine.stop()
            popover.performClose(nil)
            showTaskPrompt(
                badge: "Task Completed",
                subtitle: "Finished \"\(task.title)\" — pick your next task and timer."
            )
        }
    }

    private func handleTimerExpired(taskID: String, taskTitle: String) {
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

    func showTaskPrompt(badge: String, subtitle: String) {
        let view = TaskPromptView(
            taskStore: taskStore,
            settings: settings,
            headerBadge: badge,
            subtitle: subtitle,
            onStartTask: { [weak self] task, minutes in
                self?.startTask(task, durationMinutes: minutes)
            },
            onDismiss: { [weak self] in
                self?.overlayController.close()
            }
        )
        overlayController.show(content: view) { [weak self] in
            self?.overlayController.close()
        }
    }

    private func showTimeUpOverlay(taskID: String, taskTitle: String, chimeMutedByDND: Bool) {
        let view = TimeUpOverlayView(
            taskTitle: taskTitle,
            chimeMutedByDND: chimeMutedByDND,
            onMarkDone: { [weak self] in
                guard let self else { return }
                self.taskStore.markCompleted(taskID: taskID)
                self.timerEngine.stop()
                self.showTaskPrompt(
                    badge: "Task Completed",
                    subtitle: "Finished \"\(taskTitle)\" — pick your next task and timer."
                )
            },
            onSnooze: { [weak self] minutes in
                guard let self else { return }
                self.overlayController.close()
                self.timerEngine.snooze(minutes: minutes)
            },
            onSwitchTask: { [weak self] in
                guard let self else { return }
                self.timerEngine.stop()
                self.showTaskPrompt(
                    badge: "Switch Task",
                    subtitle: "Pick your next focus task and timer."
                )
            },
            onDismiss: { [weak self] in
                self?.overlayController.close()
            }
        )
        overlayController.show(content: view) { [weak self] in
            self?.overlayController.close()
        }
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
            isDNDActive: { [weak self] in
                self?.focusDetector.isDoNotDisturbActive() ?? false
            }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 520),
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
