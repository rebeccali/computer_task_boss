import AppKit
import SwiftUI
import TaskBossCore
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var taskStore: MarkdownTaskStore
    @ObservedObject var launchAtLogin: LaunchAtLoginManager

    let onTestChime: () -> Void
    let onTestPrompt: () -> Void
    let onTestMorningPrompt: () -> Void
    let focusStatusProvider: () -> FocusModeStatus

    @State private var focusStatus: FocusModeStatus = .inactive

    private let presetChoices = [15, 25, 45, 60]

    var body: some View {
        Form {
            Section("When to Show Task Prompt") {
                Toggle("Screen wakes from sleep (display off → on)", isOn: $settings.triggerOnScreenWake)
                Toggle("Laptop opens / Mac wakes from sleep", isOn: $settings.triggerOnSystemWake)
                Toggle("Screen unlock / login", isOn: $settings.triggerOnUnlock)
                Toggle("When Task Boss launches", isOn: $settings.triggerOnAppLaunch)
                Toggle("Prompt even when a focus timer is already running", isOn: $settings.promptWhenTimerRunning)

                HStack {
                    Text("Wake debounce (\(Int(settings.wakeCooldownSeconds))s)")
                    Slider(value: $settings.wakeCooldownSeconds, in: 2...30, step: 1)
                }

                HStack {
                    Button("Preview Full-Screen Prompt") {
                        onTestPrompt()
                    }
                    Spacer()
                }
                .padding(.top, 2)
            }

            Section("Task List (Markdown File)") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(settings.markdownFilePath)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)

                    HStack(spacing: 10) {
                        Button("Choose File…") {
                            chooseMarkdownFile()
                        }
                        Button("Open in Editor") {
                            NSWorkspace.shared.open(settings.markdownFileURL)
                        }
                        Button("Reveal in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([settings.markdownFileURL])
                        }
                    }
                }
                Toggle("Clear all tasks every day at 4 AM", isOn: $settings.autoClearTasksDaily)
            }

            Section("Weekly Note (Obsidian)") {
                Toggle("Morning prompt suggests tasks from my weekly note", isOn: $settings.weeklyNoteEnabled)
                VStack(alignment: .leading, spacing: 4) {
                    TextField("Weekly note path", text: $settings.weeklyNotePathTemplate)
                        .font(.system(size: 12, design: .monospaced))
                        .textFieldStyle(.roundedBorder)
                    Text("Tokens: {year}, {quarter}, {monday} (YYYY-MM-DD). Last week's note is used until this week's exists.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("This week: \(currentWeeklyNotePath)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                .disabled(!settings.weeklyNoteEnabled)
                Stepper(
                    "Tasks to add each morning: \(settings.morningSuggestionCount)",
                    value: $settings.morningSuggestionCount,
                    in: 0...15
                )
                .disabled(!settings.weeklyNoteEnabled)
                HStack {
                    Button("Preview Morning Prompt") {
                        onTestMorningPrompt()
                    }
                    Button("Reset Path") {
                        settings.weeklyNotePathTemplate = WeeklyNoteLocator.defaultTemplate
                    }
                    Spacer()
                }
                .disabled(!settings.weeklyNoteEnabled)
            }

            Section("Timer & Gentle Chime") {
                Picker("Default timer preset", selection: $settings.defaultPresetMinutes) {
                    ForEach(presetChoices, id: \.self) { mins in
                        Text("\(mins) minutes").tag(mins)
                    }
                }

                Toggle("Show task name next to the timer in the menu bar", isOn: $settings.showTaskNameInMenuBar)

                Toggle("Play gentle chime when time is up", isOn: $settings.playChimeOnTimeUp)
                Toggle("Silence chime in Do Not Disturb / Focus mode", isOn: $settings.respectDoNotDisturb)
                    .disabled(!settings.playChimeOnTimeUp)

                HStack {
                    Text("Chime volume")
                    Slider(value: $settings.chimeVolume, in: 0.1...1.0)
                        .disabled(!settings.playChimeOnTimeUp)
                    Button("Test") {
                        onTestChime()
                    }
                }

                focusStatusBanner
            }

            Section("Startup") {
                Toggle("Launch Task Boss at login", isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                ))
                if let msg = launchAtLogin.statusMessage {
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 640)
        .onAppear {
            focusStatus = focusStatusProvider()
            launchAtLogin.refreshStatus()
        }
    }

    private var currentWeeklyNotePath: String {
        let path = WeeklyNoteLocator(template: settings.weeklyNotePathTemplate).path(forWeekOf: Date())
        let exists = FileManager.default.fileExists(atPath: path)
        return (path as NSString).abbreviatingWithTildeInPath + (exists ? "" : " (not found)")
    }

    @ViewBuilder
    private var focusStatusBanner: some View {
        switch focusStatus {
        case .active:
            HStack(spacing: 6) {
                Image(systemName: "moon.fill")
                    .foregroundStyle(.purple)
                Text("Focus / Do Not Disturb is currently ON (chime will stay silent).")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        case .inactive:
            HStack(spacing: 6) {
                Image(systemName: "sun.max")
                    .foregroundStyle(.secondary)
                Text("Focus / Do Not Disturb is currently OFF.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        case .permissionRequired:
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("macOS blocked reading Focus status. Grant Full Disk Access to detect Do Not Disturb reliably.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Button("Open Privacy Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private func chooseMarkdownFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose Markdown Task File"
        var types: [UTType] = [.plainText]
        if let mdType = UTType(filenameExtension: "md") {
            types.insert(mdType, at: 0)
        }
        if let markdownType = UTType(filenameExtension: "markdown") {
            types.append(markdownType)
        }
        panel.allowedContentTypes = types
        panel.allowsOtherFileTypes = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            settings.markdownFilePath = url.path
            taskStore.updateFileURL(url, createIfMissing: false)
        }
    }
}
