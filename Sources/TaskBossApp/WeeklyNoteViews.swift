import SwiftUI
import TaskBossCore

/// One weekly-note task with a "+" that pulls it into the Task Boss list.
struct WeeklyTaskRow: View {
    let task: WeeklyNoteTask
    let onAdd: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onAdd) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isHovered ? Color.accentColor : Color.secondary.opacity(0.7))
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 3) {
                    Text(task.title)
                        .font(.system(size: 13))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let caption {
                        Text(caption)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isHovered ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.03))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("Add to today's tasks")
    }

    private var caption: String? {
        var parts: [String] = []
        if let section = task.section { parts.append(section) }
        if let due = task.dueDate {
            parts.append("📅 " + due.formatted(.dateTime.month(.abbreviated).day()))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Status line shown when the weekly note couldn't be found or has nothing left to pull.
struct WeeklyNoteEmptyState: View {
    let error: String?
    let hasTasks: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: error == nil ? "checkmark.circle" : "exclamationmark.triangle")
                .foregroundStyle(error == nil ? Color.green.opacity(0.8) : Color.orange)
            Text(error ?? (hasTasks ? "Everything from your weekly note is already in your list." : "No open tasks in your weekly note."))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
    }
}

/// Right-hand column of the morning prompt: every weekly-note task not already in the list.
struct WeeklyNoteSidebar: View {
    @ObservedObject var weeklyNoteStore: WeeklyNoteStore
    let availableTasks: [WeeklyNoteTask]
    let onAdd: (WeeklyNoteTask) -> Void
    let onOpenNote: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "calendar")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text("THIS WEEK")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Spacer()
                if weeklyNoteStore.noteURL != nil {
                    Button(action: onOpenNote) {
                        Image(systemName: "arrow.up.forward.square")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Open the weekly note")
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 24)

            Text(noteName)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .padding(.horizontal, 18)
                .padding(.top, 6)
            Text("\(availableTasks.count) more task\(availableTasks.count == 1 ? "" : "s") · click to add")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .padding(.top, 2)
                .padding(.bottom, 10)

            Divider().opacity(0.4)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if availableTasks.isEmpty {
                        WeeklyNoteEmptyState(error: weeklyNoteStore.lastError, hasTasks: !weeklyNoteStore.tasks.isEmpty)
                    }
                    ForEach(groupedSections, id: \.name) { group in
                        Text(group.name.uppercased())
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .tracking(0.7)
                            .foregroundStyle(.tertiary)
                            .padding(.top, 10)
                            .padding(.horizontal, 4)
                        ForEach(group.tasks) { task in
                            WeeklyTaskRow(task: task, onAdd: { onAdd(task) })
                                .padding(.leading, CGFloat(min(task.depth, 2)) * 12)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 14)
            }
        }
        .frame(width: 320)
        .background(Color.primary.opacity(0.03))
    }

    private var noteName: String {
        weeklyNoteStore.noteURL?.deletingPathExtension().lastPathComponent.appending(" weekly note") ?? "Weekly note"
    }

    private struct SectionGroup {
        let name: String
        let tasks: [WeeklyNoteTask]
    }

    private var groupedSections: [SectionGroup] {
        var order: [String] = []
        var buckets: [String: [WeeklyNoteTask]] = [:]
        for task in availableTasks {
            let name = task.section ?? "Other"
            if buckets[name] == nil { order.append(name) }
            buckets[name, default: []].append(task)
        }
        return order.map { SectionGroup(name: $0, tasks: buckets[$0] ?? []) }
    }
}

/// Collapsed-by-default list of weekly-note tasks for prompts after the morning one.
struct WeeklyNoteCollapsedSection: View {
    @ObservedObject var weeklyNoteStore: WeeklyNoteStore
    let availableTasks: [WeeklyNoteTask]
    let onAdd: (WeeklyNoteTask) -> Void
    var startsExpanded = false

    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    Text("FROM WEEKLY NOTE")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(0.8)
                    Text("\(availableTasks.count)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isExpanded ? "Hide weekly-note tasks" : "Show tasks from your weekly note")

            if isExpanded {
                if availableTasks.isEmpty {
                    WeeklyNoteEmptyState(error: weeklyNoteStore.lastError, hasTasks: !weeklyNoteStore.tasks.isEmpty)
                }
                ForEach(availableTasks) { task in
                    WeeklyTaskRow(task: task, onAdd: { onAdd(task) })
                        .padding(.leading, 32 + CGFloat(min(task.depth, 2)) * 12)
                        .padding(.trailing, 32)
                }
            }
        }
        .padding(.top, 12)
        .padding(.horizontal, 4)
        .onAppear {
            if startsExpanded { isExpanded = true }
        }
    }
}
