import SwiftUI
import TaskBossCore

struct TaskPromptView: View {
    @ObservedObject var taskStore: MarkdownTaskStore
    @ObservedObject var persistentStore: PersistentTaskStore
    @ObservedObject var timerEngine: TimerEngine
    @ObservedObject var settings: AppSettings
    @ObservedObject var weeklyNoteStore: WeeklyNoteStore

    /// The first prompt of the day: weekly-note sidebar instead of the collapsed section.
    let isMorning: Bool
    let headerBadge: String
    let subtitle: String
    let onStartTask: (TaskItem, Int) -> Void
    let onToggleTask: (TaskItem) -> Void
    let onDeleteTask: (TaskItem) -> Void
    let onClearTasks: () -> Void
    let onOpenWeeklyNote: () -> Void
    let onDismiss: () -> Void
    /// Opens the "From weekly note" section on appear (used for screenshots).
    var weeklySectionStartsExpanded = false

    @State private var selectedTaskID: String?
    @State private var selectedPresetMinutes: Int = 25
    @State private var customMinutesText: String = ""
    @State private var isUsingCustomDuration: Bool = false
    @State private var newTaskTitle: String = ""
    @State private var hoveredTaskID: String?
    @State private var isConfirmingClear = false
    @FocusState private var isQuickAddFocused: Bool
    @FocusState private var isCustomFieldFocused: Bool

    private let presets = [15, 25, 45, 60]

    private var allSelectableTasks: [TaskItem] {
        taskStore.incompleteTasks + persistentStore.taskItems
    }

    private var showsSidebar: Bool {
        isMorning && settings.weeklyNoteEnabled
    }

    /// Weekly-note tasks not already in the list (open or done), so pulled tasks drop out.
    private var availableWeeklyTasks: [WeeklyNoteTask] {
        guard settings.weeklyNoteEnabled else { return [] }
        return weeklyNoteStore.tasksNotIn(taskStore.tasks.map(\.title))
    }

    private var effectiveMinutes: Int? {
        if isUsingCustomDuration {
            guard let value = Int(customMinutesText.trimmingCharacters(in: .whitespaces)), value > 0 else {
                return nil
            }
            return min(value, 720)
        }
        return selectedPresetMinutes
    }

    private var selectedTask: TaskItem? {
        if let id = selectedTaskID, let found = allSelectableTasks.first(where: { $0.id == id }) {
            return found
        }
        return nil
    }

    private var canStart: Bool {
        selectedTask != nil && effectiveMinutes != nil
    }

    var body: some View {
        ZStack {
            // Full-screen frosted glass backdrop — clicking anywhere outside the card dismisses it
            VisualEffectBackground(material: .fullScreenUI, blendingMode: .behindWindow)
                .ignoresSafeArea()
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    onDismiss()
                }

            // Centered focus card, with the weekly note alongside on the morning prompt
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    headerSection
                    Divider().opacity(0.4)
                    quickAddSection
                    taskListSection
                    Divider().opacity(0.4)
                    timerAndActionFooter
                }
                .frame(width: 680)
                .frame(maxHeight: showsSidebar ? .infinity : nil, alignment: .top)

                if showsSidebar {
                    Divider().opacity(0.4)
                    WeeklyNoteSidebar(
                        weeklyNoteStore: weeklyNoteStore,
                        availableTasks: availableWeeklyTasks,
                        onAdd: addWeeklyTask,
                        onOpenNote: onOpenWeeklyNote
                    )
                }
            }
            .frame(maxHeight: 700)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.regularMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.35), radius: 36, y: 18)
            .padding(32)
        }
        .onExitCommand {
            onDismiss()
        }
        .onKeyPress(.upArrow) {
            guard !isQuickAddFocused && !isCustomFieldFocused else { return .ignored }
            moveSelection(delta: -1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            guard !isQuickAddFocused && !isCustomFieldFocused else { return .ignored }
            moveSelection(delta: 1)
            return .handled
        }
        .onKeyPress(.return) {
            guard !isQuickAddFocused && !isCustomFieldFocused else { return .ignored }
            if canStart {
                startIfReady()
                return .handled
            }
            return .ignored
        }
        .onAppear {
            selectedPresetMinutes = presets.contains(settings.defaultPresetMinutes)
                ? settings.defaultPresetMinutes
                : 25
            taskStore.load()
            ensureValidSelection()
        }
        .onChange(of: taskStore.tasks) { _, _ in
            ensureValidSelection()
        }
    }

    private var headerSection: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "target")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(headerBadge.uppercased())
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                }

                Text(isMorning ? "Good morning! What's first?" : "What are you focusing on?")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(action: onDismiss) {
                HStack(spacing: 4) {
                    Text("Skip")
                        .font(.system(size: 12, weight: .medium))
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .help("Click outside or press Esc to skip for now")
        }
        .padding(.horizontal, 28)
        .padding(.top, 24)
        .padding(.bottom, 18)
    }

    private var quickAddSection: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.and.pencil")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.accentColor)

            TextField("Add a new task and press Return…", text: $newTaskTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($isQuickAddFocused)
                .onSubmit {
                    addQuickTask()
                }

            if !newTaskTitle.trimmingCharacters(in: .whitespaces).isEmpty {
                Button("Add") {
                    addQuickTask()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    private var taskListSection: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                if taskStore.incompleteTasks.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(.green.opacity(0.85))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("All Markdown tasks caught up!")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Add a task above or pick a tracked activity below.")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 6)
                } else {
                    tasksHeader
                    ForEach(taskStore.incompleteTasks) { task in
                        taskRow(task)
                    }
                }

                // Tasks checked off here (or anywhere) stay visible so a mis-click can be undone.
                if !taskStore.completedTasks.isEmpty {
                    Text("DONE")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                        .padding(.top, 10)
                        .padding(.bottom, 2)
                        .padding(.horizontal, 4)
                    ForEach(taskStore.completedTasks) { task in
                        taskRow(task)
                    }
                }

                if !isMorning && settings.weeklyNoteEnabled {
                    WeeklyNoteCollapsedSection(
                        weeklyNoteStore: weeklyNoteStore,
                        availableTasks: availableWeeklyTasks,
                        onAdd: addWeeklyTask,
                        startsExpanded: weeklySectionStartsExpanded
                    )
                }

                // Always-available persistent tasks (Gaming, Browsing) with 7-day rolling hours
                HStack {
                    Text("ALWAYS AVAILABLE")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("PAST 7 DAYS")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .tracking(0.6)
                        .foregroundStyle(.tertiary)
                }
                .padding(.top, 12)
                .padding(.bottom, 2)
                .padding(.horizontal, 4)

                ForEach(persistentStore.persistentTasks) { pTask in
                    HStack(spacing: 6) {
                        // Lines up with the check-off column above; tracked activities can't be completed.
                        Color.clear.frame(width: 26, height: 26)
                        persistentTaskRow(pTask)
                        // Keeps rows aligned with the remove button column above; built-ins can't be removed.
                        Color.clear.frame(width: 26, height: 26)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
        }
        // On the morning prompt the card is as tall as the sidebar, so the list takes the extra room.
        .frame(minHeight: 220, maxHeight: showsSidebar ? .infinity : 340)
    }

    private var tasksHeader: some View {
        HStack(spacing: 10) {
            Text("TASKS")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(.secondary)
            Spacer()
            if isConfirmingClear {
                Button("Clear all tasks?") {
                    isConfirmingClear = false
                    onClearTasks()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.red)
                Button("Cancel") {
                    isConfirmingClear = false
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            } else {
                Button {
                    isConfirmingClear = true
                } label: {
                    Label("Clear", systemImage: "xmark.bin")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Clear all tasks (also happens automatically at 4 AM). Gaming and Browsing stay.")
            }
        }
        .padding(.bottom, 2)
        .padding(.horizontal, 4)
    }

    private func taskRow(_ task: TaskItem) -> some View {
        let isHovered = (hoveredTaskID == task.id)
        return HStack(spacing: 6) {
            checkOffButton(task)

            if task.isCompleted {
                completedTaskLabel(task)
            } else {
                taskSelectButton(task)
            }

            Button {
                onDeleteTask(task)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Remove this task from the list")
            .opacity(isHovered ? 1 : 0)
            .allowsHitTesting(isHovered)
        }
        .onHover { hovering in
            if hovering {
                hoveredTaskID = task.id
            } else if hoveredTaskID == task.id {
                hoveredTaskID = nil
            }
        }
    }

    private func checkOffButton(_ task: TaskItem) -> some View {
        Button {
            onToggleTask(task)
        } label: {
            Image(systemName: task.isCompleted ? "checkmark.square.fill" : "square")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(task.isCompleted ? Color.green : Color.secondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(task.isCompleted ? "Mark incomplete" : "Check off task")
    }

    private func completedTaskLabel(_ task: TaskItem) -> some View {
        Text(task.title)
            .font(.system(size: 14))
            .strikethrough(true, color: .secondary)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func taskSelectButton(_ task: TaskItem) -> some View {
        let isSelected = (task.id == selectedTaskID)
        return Button {
            selectedTaskID = task.id
            isQuickAddFocused = false
            isCustomFieldFocused = false
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)

                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title)
                        .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if let section = task.section, section.lowercased() != "tasks" {
                        Text(section)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if isSelected {
                    Text("Selected")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                        .fixedSize()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor.opacity(0.6) : Color.clear,
                        lineWidth: 1.5
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func persistentTaskRow(_ pTask: PersistentTask) -> some View {
        let isSelected = (pTask.id == selectedTaskID)
        let extra = timerEngine.currentUncommittedElapsedSeconds(for: pTask.id)
        let hoursText = persistentStore.formattedPast7Days(for: pTask.id, extraActiveSeconds: extra)

        return Button {
            selectedTaskID = pTask.id
            isQuickAddFocused = false
            isCustomFieldFocused = false
        } label: {
            HStack(spacing: 12) {
                Image(systemName: pTask.iconName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(width: 20)

                Text(pTask.title)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(.primary)

                Spacer()

                Text(hoursText)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(isSelected ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.06))
                    )
                    .fixedSize()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor.opacity(0.6) : Color.clear,
                        lineWidth: 1.5
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private var timerAndActionFooter: some View {
        VStack(spacing: 16) {
            HStack(spacing: 8) {
                Text("Timer:")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize()

                ForEach(presets, id: \.self) { minutes in
                    let active = !isUsingCustomDuration && selectedPresetMinutes == minutes
                    Button {
                        isUsingCustomDuration = false
                        selectedPresetMinutes = minutes
                        isCustomFieldFocused = false
                    } label: {
                        Text("\(minutes)m")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .fixedSize()
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(
                                Capsule().fill(active ? Color.accentColor : Color.primary.opacity(0.08))
                            )
                            .foregroundStyle(active ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                }

                // Custom duration pill with ample right padding and non-wrapping "min" label
                HStack(spacing: 5) {
                    TextField("Custom", text: $customMinutesText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .frame(width: 58)
                        .multilineTextAlignment(.center)
                        .focused($isCustomFieldFocused)
                        .onChange(of: customMinutesText) { _, newValue in
                            let filtered = newValue.filter(\.isNumber)
                            if filtered != newValue {
                                customMinutesText = filtered
                            }
                            isUsingCustomDuration = !filtered.isEmpty
                        }
                        .onSubmit {
                            startIfReady()
                        }

                    Text("min")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.leading, 10)
                .padding(.trailing, 14)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(isUsingCustomDuration ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                )
                .overlay(
                    Capsule().strokeBorder(
                        isUsingCustomDuration ? Color.accentColor : Color.clear,
                        lineWidth: 1.2
                    )
                )
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 0)
            }

            HStack {
                Text("↑/↓ select • Return start • Esc or click outside to dismiss")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)

                Spacer()

                Button {
                    startIfReady()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 12))
                        if let mins = effectiveMinutes {
                            Text("Start Focus (\(mins) min)")
                                .font(.system(size: 14, weight: .semibold))
                        } else {
                            Text("Enter Valid Minutes")
                                .font(.system(size: 14, weight: .semibold))
                        }
                    }
                    .fixedSize()
                    .padding(.horizontal, 22)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(canStart ? Color.accentColor : Color.secondary.opacity(0.3))
                    )
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(!canStart)
                .keyboardShortcut(.return, modifiers: [.command])
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
    }

    private func ensureValidSelection() {
        let all = allSelectableTasks
        guard !all.isEmpty else {
            selectedTaskID = nil
            return
        }
        if let id = selectedTaskID, all.contains(where: { $0.id == id }) {
            return
        }
        selectedTaskID = all.first?.id
    }

    private func moveSelection(delta: Int) {
        let all = allSelectableTasks
        guard !all.isEmpty else { return }
        guard let currentID = selectedTaskID,
              let idx = all.firstIndex(where: { $0.id == currentID })
        else {
            selectedTaskID = all.first?.id
            return
        }
        let nextIndex = max(0, min(all.count - 1, idx + delta))
        selectedTaskID = all[nextIndex].id
    }

    private func addQuickTask() {
        let trimmed = newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let created = taskStore.addTask(title: trimmed) {
            selectedTaskID = created.id
            newTaskTitle = ""
            isQuickAddFocused = false
        }
    }

    private func addWeeklyTask(_ weeklyTask: WeeklyNoteTask) {
        if let created = taskStore.addTask(title: weeklyTask.title) {
            selectedTaskID = created.id
        }
    }

    private func startIfReady() {
        guard let task = selectedTask, let mins = effectiveMinutes else { return }
        onStartTask(task, mins)
    }
}
