import Combine
import Foundation

/// Persistent user preferences for Task Boss.
@MainActor
public final class AppSettings: ObservableObject {
    private enum Keys {
        static let trackedActivities = "taskboss.trackedActivities"
        static let markdownFilePath = "taskboss.markdownFilePath"
        static let triggerOnScreenWake = "taskboss.triggerOnScreenWake"
        static let triggerOnSystemWake = "taskboss.triggerOnSystemWake"
        static let triggerOnUnlock = "taskboss.triggerOnUnlock"
        static let triggerOnAppLaunch = "taskboss.triggerOnAppLaunch"
        static let promptWhenTimerRunning = "taskboss.promptWhenTimerRunning"
        static let playChimeOnTimeUp = "taskboss.playChimeOnTimeUp"
        static let respectDoNotDisturb = "taskboss.respectDoNotDisturb"
        static let chimeVolume = "taskboss.chimeVolume"
        static let defaultPresetMinutes = "taskboss.defaultPresetMinutes"
        static let wakeCooldownSeconds = "taskboss.wakeCooldownSeconds"
        static let autoClearTasksDaily = "taskboss.autoClearTasksDaily"
        static let lastTaskClearDate = "taskboss.lastTaskClearDate"
        static let weeklyNoteEnabled = "taskboss.weeklyNoteEnabled"
        static let weeklyNotePathTemplate = "taskboss.weeklyNotePathTemplate"
        static let morningSuggestionCount = "taskboss.morningSuggestionCount"
        static let lastMorningPromptDate = "taskboss.lastMorningPromptDate"
        static let showTaskNameInMenuBar = "taskboss.showTaskNameInMenuBar"
    }

    private let defaults: UserDefaults

    /// Includes removed activities so they can be restored with their original IDs.
    @Published public var trackedActivities: [PersistentTask] {
        didSet {
            if let data = try? JSONEncoder().encode(trackedActivities) {
                defaults.set(data, forKey: Keys.trackedActivities)
            }
        }
    }

    @Published public var markdownFilePath: String {
        didSet { defaults.set(markdownFilePath, forKey: Keys.markdownFilePath) }
    }

    /// Trigger when display wakes from screen off / display sleep.
    @Published public var triggerOnScreenWake: Bool {
        didSet { defaults.set(triggerOnScreenWake, forKey: Keys.triggerOnScreenWake) }
    }

    /// Trigger when Mac wakes from system sleep / laptop lid open.
    @Published public var triggerOnSystemWake: Bool {
        didSet { defaults.set(triggerOnSystemWake, forKey: Keys.triggerOnSystemWake) }
    }

    /// Trigger when user unlocks the screen / logs back in.
    @Published public var triggerOnUnlock: Bool {
        didSet { defaults.set(triggerOnUnlock, forKey: Keys.triggerOnUnlock) }
    }

    /// Trigger immediately when Task Boss launches (e.g. on macOS login).
    @Published public var triggerOnAppLaunch: Bool {
        didSet { defaults.set(triggerOnAppLaunch, forKey: Keys.triggerOnAppLaunch) }
    }

    /// Whether wake events should re-prompt even if a focus timer is already running.
    @Published public var promptWhenTimerRunning: Bool {
        didSet { defaults.set(promptWhenTimerRunning, forKey: Keys.promptWhenTimerRunning) }
    }

    @Published public var playChimeOnTimeUp: Bool {
        didSet { defaults.set(playChimeOnTimeUp, forKey: Keys.playChimeOnTimeUp) }
    }

    @Published public var respectDoNotDisturb: Bool {
        didSet { defaults.set(respectDoNotDisturb, forKey: Keys.respectDoNotDisturb) }
    }

    @Published public var chimeVolume: Double {
        didSet { defaults.set(chimeVolume, forKey: Keys.chimeVolume) }
    }

    @Published public var defaultPresetMinutes: Int {
        didSet { defaults.set(defaultPresetMinutes, forKey: Keys.defaultPresetMinutes) }
    }

    @Published public var wakeCooldownSeconds: TimeInterval {
        didSet { defaults.set(wakeCooldownSeconds, forKey: Keys.wakeCooldownSeconds) }
    }

    /// Clear all Markdown tasks every day at 4 AM local time.
    @Published public var autoClearTasksDaily: Bool {
        didSet { defaults.set(autoClearTasksDaily, forKey: Keys.autoClearTasksDaily) }
    }

    /// When tasks were last cleared (automatically or manually). `nil` until the first check runs.
    @Published public var lastTaskClearDate: Date? {
        didSet { defaults.set(lastTaskClearDate, forKey: Keys.lastTaskClearDate) }
    }

    /// Read the Obsidian weekly note: a morning prompt with suggestions, and a pick list in later prompts.
    @Published public var weeklyNoteEnabled: Bool {
        didSet { defaults.set(weeklyNoteEnabled, forKey: Keys.weeklyNoteEnabled) }
    }

    /// Path to the weekly note with `{year}`, `{quarter}` and `{monday}` tokens. See `WeeklyNoteLocator`.
    @Published public var weeklyNotePathTemplate: String {
        didSet { defaults.set(weeklyNotePathTemplate, forKey: Keys.weeklyNotePathTemplate) }
    }

    /// How many weekly-note tasks the morning prompt adds to the list.
    @Published public var morningSuggestionCount: Int {
        didSet { defaults.set(morningSuggestionCount, forKey: Keys.morningSuggestionCount) }
    }

    /// When the morning (first-of-the-day) prompt last appeared. `nil` until it has appeared once.
    @Published public var lastMorningPromptDate: Date? {
        didSet { defaults.set(lastMorningPromptDate, forKey: Keys.lastMorningPromptDate) }
    }

    /// Show the running task's name next to the timer in the menu bar. Off by default: on a
    /// notched MacBook a wide item pushes other menu bar icons (e.g. AeroSpace's) out of sight.
    @Published public var showTaskNameInMenuBar: Bool {
        didSet { defaults.set(showTaskNameInMenuBar, forKey: Keys.showTaskNameInMenuBar) }
    }

    public var markdownFileURL: URL {
        URL(fileURLWithPath: (markdownFilePath as NSString).expandingTildeInPath)
    }

    public static var defaultMarkdownPath: String {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents")
        return docs.appendingPathComponent("task-boss-tasks.md").path
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        self.trackedActivities = defaults.data(forKey: Keys.trackedActivities)
            .flatMap { try? JSONDecoder().decode([PersistentTask].self, from: $0) }
            ?? PersistentTask.defaults
        self.markdownFilePath = defaults.string(forKey: Keys.markdownFilePath) ?? Self.defaultMarkdownPath
        self.triggerOnScreenWake = defaults.object(forKey: Keys.triggerOnScreenWake) as? Bool ?? true
        self.triggerOnSystemWake = defaults.object(forKey: Keys.triggerOnSystemWake) as? Bool ?? true
        self.triggerOnUnlock = defaults.object(forKey: Keys.triggerOnUnlock) as? Bool ?? true
        self.triggerOnAppLaunch = defaults.object(forKey: Keys.triggerOnAppLaunch) as? Bool ?? true
        self.promptWhenTimerRunning = defaults.object(forKey: Keys.promptWhenTimerRunning) as? Bool ?? false
        self.playChimeOnTimeUp = defaults.object(forKey: Keys.playChimeOnTimeUp) as? Bool ?? true
        self.respectDoNotDisturb = defaults.object(forKey: Keys.respectDoNotDisturb) as? Bool ?? true
        self.chimeVolume = defaults.object(forKey: Keys.chimeVolume) as? Double ?? 0.55
        self.defaultPresetMinutes = defaults.object(forKey: Keys.defaultPresetMinutes) as? Int ?? 25
        self.wakeCooldownSeconds = defaults.object(forKey: Keys.wakeCooldownSeconds) as? TimeInterval ?? 8.0
        self.autoClearTasksDaily = defaults.object(forKey: Keys.autoClearTasksDaily) as? Bool ?? true
        self.lastTaskClearDate = defaults.object(forKey: Keys.lastTaskClearDate) as? Date
        self.weeklyNoteEnabled = defaults.object(forKey: Keys.weeklyNoteEnabled) as? Bool ?? true
        self.weeklyNotePathTemplate = defaults.string(forKey: Keys.weeklyNotePathTemplate) ?? WeeklyNoteLocator.defaultTemplate
        self.morningSuggestionCount = defaults.object(forKey: Keys.morningSuggestionCount) as? Int ?? 5
        self.lastMorningPromptDate = defaults.object(forKey: Keys.lastMorningPromptDate) as? Date
        self.showTaskNameInMenuBar = defaults.object(forKey: Keys.showTaskNameInMenuBar) as? Bool ?? false
    }
}
