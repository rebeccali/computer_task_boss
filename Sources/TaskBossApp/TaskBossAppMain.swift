import AppKit

@main
@MainActor
final class TaskBossAppDelegate: NSObject, NSApplicationDelegate {
    private var coordinator: AppCoordinator?

    static func main() {
        // Screenshot mode for CI: render sample prompts to PNGs and exit without touching real data.
        if let outputDirectory = PreviewRenderer.outputDirectory(from: CommandLine.arguments) {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            PreviewRenderer.run(outputDirectory: outputDirectory)
            exit(0)
        }

        // Single-instance guard: prevent duplicate menu bar icons if launched from two paths
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0 != NSRunningApplication.current }
            if !others.isEmpty {
                others.first?.activate(options: [])
                return
            }
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = TaskBossAppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let coordinator = AppCoordinator()
        self.coordinator = coordinator
        coordinator.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator?.shutdown()
    }
}
