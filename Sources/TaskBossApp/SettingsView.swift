import AppKit
import SwiftUI
import TaskBossCore

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var taskStore: MarkdownTaskStore
    @ObservedObject var launchAtLogin: LaunchAtLoginManager

    let onTestChime: () -> Void
    let onTestPrompt: () -> Void
    let isDNDActive: () -> Bool

    @State private var dndCurrentlyActive = false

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
                    Button("Preview Full-Screen Prompt") {
                        onTestPrompt()
                    }
                    Spacer()
                }
                .padding(.top, 4)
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
            }

            Section("Timer & Gentle Chime") {
                Picker("Default timer preset", selection: $settings.defaultPresetMinutes) {
                    ForEach(presetChoices, id: \.self) { mins in
                        Text("\(mins) minutes").tag(mins)
                    }
                }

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

                HStack(spacing: 6) {
                    Image(systemName: dndCurrentlyActive ? "moon.fill" : "sun.max")
                        .foregroundStyle(dndCurrentlyActive ? .purple : .secondary)
                    Text(dndCurrentlyActive ? "Focus / Do Not Disturb is currently ON" : "Focus / Do Not Disturb is currently OFF")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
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
        .frame(width: 500, height: 520)
        .onAppear {
            dndCurrentlyActive = isDNDActive()
            launchAtLogin.refreshStatus()
        }
    }

    private func chooseMarkdownFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose Markdown Task File"
        panel.allowedContentTypes = [.plainText]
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
