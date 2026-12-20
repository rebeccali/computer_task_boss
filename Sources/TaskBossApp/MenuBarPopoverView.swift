import SwiftUI
import TaskBossCore

struct MenuBarPopoverView: View {
    @ObservedObject var taskStore: MarkdownTaskStore
    @ObservedObject var persistentStore: PersistentTaskStore
    @ObservedObject var timerEngine: TimerEngine
    @ObservedObject var settings: AppSettings
    @ObservedObject var updateMonitor: UpdateMonitor

    let onToggleTask: (TaskItem) -> Void
    let onDeleteTask: (TaskItem) -> Void
    let onClearTasks: () -> Void
    let onStartTask: (TaskItem, Int) -> Void
    let onOpenFullPrompt: () -> Void
    let onOpenMarkdownFile: () -> Void
    let onOpenSettings: () -> Void
    let onRestartForUpdate: () -> Void
    let onQuit: () -> Void

    @State private var newTaskTitle = ""
    @State private var showCompleted = false
    @State private var hoveredTaskID: String?
    @State private var isConfirmingClear = false

    var body: some View {
        VStack(spacing: 0) {
            activeSessionBanner
            quickAddBar
            Divider()
            taskListScroll
            Divider()
            footerBar
            updateBanner
        }
        .frame(width: 350)
        .frame(maxHeight: 540)
        .onAppear {
            taskStore.load()
            isConfirmingClear = false
        }
    }

    @ViewBuilder
    private var activeSessionBanner: some View {
        switch timerEngine.state {
        case .idle:
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Task Boss")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    Text("No active focus timer")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Pick Task") {
                    onOpenFullPrompt()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.primary.opacity(0.03))

        case .running(_, let title, _, _), .paused(_, let title, _, _):
            let isPaused = timerEngine.state.isPaused
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Label(isPaused ? "PAUSED" : "FOCUSING", systemImage: isPaused ? "pause.circle.fill" : "timer")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(isPaused ? .orange : Color.accentColor)
                    Spacer()
                    Text(TimerFormatter.format(seconds: timerEngine.remainingSeconds))
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .foregroundStyle(.primary)
                }

                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)

                ProgressView(value: timerEngine.progress)
                    .tint(isPaused ? .orange : Color.accentColor)

                HStack(spacing: 8) {
                    Button(isPaused ? "Resume" : "Pause") {
                        if isPaused { timerEngine.resume() } else { timerEngine.pause() }
                    }
                    .controlSize(.small)

                    Button("-10m") {
                        timerEngine.shorten(minutes: 10)
                    }
                    .controlSize(.small)
                    .disabled(timerEngine.remainingSeconds <= 60)
                    .help("Take 10 minutes off the current timer")

                    Button("+10m") {
                        timerEngine.extend(minutes: 10)
                    }
                    .controlSize(.small)
                    .help("Add 10 minutes to the current timer")

                    Spacer()

                    Button("Stop") {
                        timerEngine.stop()
                    }
                    .controlSize(.small)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .background(Color.accentColor.opacity(0.08))

        case .expired(_, let title, _):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("TIME'S UP", systemImage: "bell.badge.fill")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.red)
                    Spacer()
                }
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                HStack(spacing: 8) {
                    Button("Snooze 10m") { timerEngine.snooze(minutes: 10) }
                        .controlSize(.small)
                    Button("Snooze 30m") { timerEngine.snooze(minutes: 30) }
                        .controlSize(.small)
                    Spacer()
                    Button("Pick Next") { onOpenFullPrompt() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
            .padding(14)
            .background(Color.red.opacity(0.08))
        }
    }

    private var quickAddBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.and.pencil")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            TextField("Add a task…", text: $newTaskTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .onSubmit {
                    addQuickTask()
                }
            if !newTaskTitle.trimmingCharacters(in: .whitespaces).isEmpty {
                Button("Add") {
                    addQuickTask()
                }
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private var taskListScroll: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if let error = taskStore.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .padding(10)
                }

                if taskStore.incompleteTasks.isEmpty {
                    Text("No open tasks in your Markdown file.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 14)
                } else {
                    ForEach(taskStore.incompleteTasks) { task in
                        popoverTaskRow(task)
                    }
                }

                if !persistentStore.persistentTasks.isEmpty {
                    Divider()
                        .padding(.vertical, 6)

                    HStack {
                        Text("TRACKED")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("PAST 7 DAYS")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 2)

                    ForEach(persistentStore.persistentTasks) { pTask in
                        popoverPersistentRow(pTask)
                    }
                }

                if !taskStore.completedTasks.isEmpty {
                    DisclosureGroup(isExpanded: $showCompleted) {
                        ForEach(taskStore.completedTasks) { task in
                            popoverTaskRow(task)
                        }
                    } label: {
                        Text("Completed (\(taskStore.completedTasks.count))")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                    .padding(.horizontal, 6)
                }
            }
            .padding(10)
        }
        .frame(minHeight: 190, maxHeight: 330)
    }

    private func isTaskActive(_ task: TaskItem) -> Bool {
        guard let activeID = timerEngine.state.activeTaskID else { return false }
        if task.id == activeID && task.title == timerEngine.state.activeTaskTitle {
            return true
        }
        if let reconciled = taskStore.reconcileTask(id: activeID, fallbackTitle: timerEngine.state.activeTaskTitle) {
            return reconciled.id == task.id
        }
        return false
    }

    private func popoverTaskRow(_ task: TaskItem) -> some View {
        let isActive = isTaskActive(task)
        let isHovered = (hoveredTaskID == task.id)

        return HStack(spacing: 10) {
            Button {
                onToggleTask(task)
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(task.isCompleted ? .green : (isActive ? Color.accentColor : .secondary))
            }
            .buttonStyle(.plain)
            .help(task.isCompleted ? "Mark incomplete" : "Check off task")

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.system(size: 13, weight: isActive ? .semibold : .regular))
                    .strikethrough(task.isCompleted, color: .secondary)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                    .lineLimit(2)

                if isActive {
                    Text("Current focus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }

            Spacer(minLength: 4)

            if !task.isCompleted && !isActive && isHovered {
                Button {
                    onStartTask(task, settings.defaultPresetMinutes)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10))
                        .padding(5)
                        .background(Circle().fill(Color.accentColor.opacity(0.16)))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .help(playHelp(for: "this task"))
            }

            if isHovered {
                Button {
                    onDeleteTask(task)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .padding(4)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove this task from the list")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isActive ? Color.accentColor.opacity(0.1) : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
        )
        .onHover { hovering in
            hoveredTaskID = hovering ? task.id : nil
        }
    }

    private func popoverPersistentRow(_ pTask: PersistentTask) -> some View {
        let isActive = (timerEngine.state.activeTaskID == pTask.id)
        let isHovered = (hoveredTaskID == pTask.id)
        let extra = timerEngine.currentUncommittedElapsedSeconds(for: pTask.id)
        let hoursText = persistentStore.formattedPast7Days(for: pTask.id, extraActiveSeconds: extra)

        return HStack(spacing: 10) {
            TrackedActivityIcon(name: pTask.iconName)
                .font(.system(size: 14))
                .foregroundStyle(isActive ? Color.accentColor : .secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 1) {
                Text(pTask.title)
                    .font(.system(size: 13, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(.primary)

                if isActive {
                    Text("Tracking now")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }

            Spacer(minLength: 4)

            Text(hoursText)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(isActive ? Color.accentColor : .secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(isActive ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06))
                )
                .fixedSize()

            if !isActive && isHovered {
                Button {
                    onStartTask(pTask.asTaskItem, settings.defaultPresetMinutes)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10))
                        .padding(5)
                        .background(Circle().fill(Color.accentColor.opacity(0.16)))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .help(playHelp(for: pTask.title))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isActive ? Color.accentColor.opacity(0.1) : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
        )
        .onHover { hovering in
            hoveredTaskID = hovering ? pTask.id : nil
        }
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            Button(action: onOpenMarkdownFile) {
                Label("Edit .md", systemImage: "doc.text")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Open \(settings.markdownFileURL.lastPathComponent)")

            clearTasksButton

            Spacer()

            Button(action: onOpenFullPrompt) {
                Label("Prompt", systemImage: "macwindow")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Open full-screen task prompt")

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 13))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Settings")

            Button(action: onQuit) {
                Image(systemName: "power")
                    .font(.system(size: 13))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Quit Task Boss")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// Small "Update ready" strip at the very bottom, shown when CI has staged a newer build.
    @ViewBuilder
    private var updateBanner: some View {
        if let update = updateMonitor.pendingUpdate {
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Update ready")
                        .font(.system(size: 12, weight: .semibold))
                    Text(timerEngine.state.isActiveOrPaused
                         ? "Restarting will stop your current timer."
                         : "Version \(update.displayLabel)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("Restart") {
                    onRestartForUpdate()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("Quit, install the new build, and reopen Task Boss")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.accentColor.opacity(0.08))
        }
    }

    /// Two-step "Clear" button: the first click asks for confirmation, the second clears every Markdown task.
    @ViewBuilder
    private var clearTasksButton: some View {
        if isConfirmingClear {
            HStack(spacing: 6) {
                Button("Clear all?") {
                    isConfirmingClear = false
                    onClearTasks()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.red)
                .help("Remove every task from your Markdown file (tracked activities stay)")

                Button("Cancel") {
                    isConfirmingClear = false
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
        } else {
            Button {
                isConfirmingClear = true
            } label: {
                Label("Clear", systemImage: "xmark.bin")
                    .font(.system(size: 12))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(taskStore.tasks.isEmpty)
            .help("Clear all tasks (also happens automatically at 4 AM)")
        }
    }

    private func playHelp(for name: String) -> String {
        if timerEngine.state.isActiveOrPaused {
            return "Switch the current timer to \(name), keeping the time left"
        }
        return "Start \(settings.defaultPresetMinutes)m timer for \(name)"
    }

    private func addQuickTask() {
        let trimmed = newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if taskStore.addTask(title: trimmed) != nil {
            newTaskTitle = ""
        }
    }
}
