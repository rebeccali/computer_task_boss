import AppKit
import SwiftUI
import TaskBossCore

/// `TaskBoss --render-previews <dir>` draws the task prompt with sample data to PNGs and exits.
/// CI uses it to attach screenshots to pull requests. Never touches the real task file, vault or settings.
@MainActor
enum PreviewRenderer {
    static let flag = "--render-previews"

    static func outputDirectory(from arguments: [String]) -> URL? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
    }

    private static let sampleWeeklyNote = """
    # 2026-11-30 Week
    > [!NOTE]
    > Goals this Week:
    > - [ ] Draft the fusion materials post
    > - [ ] Set up an accountability check-in
    ## Job stuff
    - [ ] Apply to the cofounder matching program
    - [ ] Talk to Lauren about the research path
    \t- [ ] Read the techno-economic analysis primer
    - [ ] Follow up with the climate fund 📅 2026-12-03
    ## Side projects
    - [ ] Reach back out to Toph
    - [ ] Sketch the STEP → drawing design doc
    ## Chores
    - [ ] Return the stylus and zipper
    - [ ] Install Tailscale on the Mac mini
    ## Reading
    - [ ] Drive by Daniel Pink
    - [ ] The contrails explainer
    """

    static func run(outputDirectory: URL) {
        let fm = FileManager.default
        try? fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let scratch = fm.temporaryDirectory.appendingPathComponent("taskboss-preview-\(UUID().uuidString)")
        try? fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }

        let defaults = UserDefaults(suiteName: "taskboss.preview.\(UUID().uuidString)") ?? .standard
        let settings = AppSettings(defaults: defaults)
        let persistentStore = PersistentTaskStore(fileURL: scratch.appendingPathComponent("activity.json"))
        let timerEngine = TimerEngine(autoScheduleTicks: false)

        let weeklyStore = WeeklyNoteStore(template: "")
        weeklyStore.setTasks(
            WeeklyNoteParser.parse(sampleWeeklyNote),
            noteURL: URL(fileURLWithPath: "/vault/Journal/2026-Q4/2026-11-30.md")
        )

        // Morning: the suggested five were added to an otherwise empty list.
        let morningFile = scratch.appendingPathComponent("morning.md")
        let picks = WeeklyTaskSuggester.suggest(from: weeklyStore.tasks, excluding: [], count: 5, today: Date())
        try? (["# Tasks", ""] + picks.map { "- [ ] \($0.title)" }).joined(separator: "\n")
            .write(to: morningFile, atomically: true, encoding: .utf8)
        let morningStore = MarkdownTaskStore(fileURL: morningFile, createIfMissing: false, startWatching: false)

        render(
            name: "morning-prompt",
            size: NSSize(width: 1120, height: 780),
            view: prompt(
                taskStore: morningStore, persistentStore: persistentStore, timerEngine: timerEngine,
                settings: settings, weeklyStore: weeklyStore, isMorning: true, expanded: false,
                badge: "Good Morning",
                subtitle: "Added \(picks.count) tasks from your weekly note. Pull in more on the right."
            ),
            to: outputDirectory
        )

        // Later in the day: the weekly note is a collapsed section; shown open here.
        let laterFile = scratch.appendingPathComponent("later.md")
        try? (["# Tasks", ""] + picks.prefix(3).map { "- [ ] \($0.title)" } + ["- [x] \(picks.last?.title ?? "Done")"])
            .joined(separator: "\n")
            .write(to: laterFile, atomically: true, encoding: .utf8)
        let laterStore = MarkdownTaskStore(fileURL: laterFile, createIfMissing: false, startWatching: false)

        for expanded in [false, true] {
            render(
                name: expanded ? "later-prompt-expanded" : "later-prompt-collapsed",
                size: NSSize(width: 800, height: expanded ? 900 : 780),
                view: prompt(
                    taskStore: laterStore, persistentStore: persistentStore, timerEngine: timerEngine,
                    settings: settings, weeklyStore: weeklyStore, isMorning: false, expanded: expanded,
                    badge: "Screen Awake",
                    subtitle: "Choose a task and set a timer to start your session."
                ),
                to: outputDirectory
            )
        }

        render(name: "menu-bar-item", size: NSSize(width: 520, height: 150), view: AnyView(MenuBarItemPreview()), to: outputDirectory)
    }

/// The running-timer menu bar item, with the task name (old default, now a setting) and without.
private struct MenuBarItemPreview: View {
    private let task = "checking cabin website"
    private let remaining: TimeInterval = 168

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            row("Default (timer only)", TimerFormatter.menuBarLabel(taskTitle: task, remainingSeconds: remaining, maxTaskCharacters: 0))
            row("“Show task name” on", TimerFormatter.menuBarLabel(taskTitle: task, remainingSeconds: remaining))
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ caption: String, _ label: String) -> some View {
        HStack(spacing: 16) {
            Text(caption)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 150, alignment: .leading)
            HStack(spacing: 4) {
                Image(systemName: "timer")
                Text(label).font(.system(size: 13, weight: .medium).monospacedDigit())
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
            .foregroundStyle(.white)
        }
    }
}

    // swiftlint:disable:next function_parameter_count
    private static func prompt(
        taskStore: MarkdownTaskStore,
        persistentStore: PersistentTaskStore,
        timerEngine: TimerEngine,
        settings: AppSettings,
        weeklyStore: WeeklyNoteStore,
        isMorning: Bool,
        expanded: Bool,
        badge: String,
        subtitle: String
    ) -> AnyView {
        AnyView(
            TaskPromptView(
                taskStore: taskStore,
                persistentStore: persistentStore,
                timerEngine: timerEngine,
                settings: settings,
                weeklyNoteStore: weeklyStore,
                isMorning: isMorning,
                headerBadge: badge,
                subtitle: subtitle,
                onStartTask: { _, _ in },
                onToggleTask: { _ in },
                onDeleteTask: { _ in },
                onClearTasks: {},
                onOpenWeeklyNote: {},
                onDismiss: {},
                weeklySectionStartsExpanded: expanded
            )
        )
    }

    private static func render(name: String, size: NSSize, view: AnyView, to directory: URL) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.24, alpha: 1)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        window.contentView = hosting
        window.orderFrontRegardless()

        // Let SwiftUI lay out and run onAppear (the expanded section opens there).
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            let url = directory.appendingPathComponent("\(name).png")
            try? data.write(to: url)
            print("Rendered \(url.path)")
        }
        window.orderOut(nil)
    }
}
