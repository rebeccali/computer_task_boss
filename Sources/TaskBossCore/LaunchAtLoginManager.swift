import Foundation
import ServiceManagement

/// Manages macOS Launch at Login registration via `SMAppService.mainApp`.
@MainActor
public final class LaunchAtLoginManager: ObservableObject {
    @Published public private(set) var isEnabled: Bool = false
    @Published public private(set) var statusMessage: String?

    public init() {
        refreshStatus()
    }

    public func refreshStatus() {
        let status = SMAppService.mainApp.status
        isEnabled = (status == .enabled)
        switch status {
        case .enabled:
            statusMessage = "Task Boss will open automatically when you log in."
        case .requiresApproval:
            statusMessage = "Approve Task Boss in System Settings → General → Login Items."
        case .notRegistered:
            statusMessage = nil
        case .notFound:
            statusMessage = "Install Task Boss.app in /Applications to enable Launch at Login."
        @unknown default:
            statusMessage = nil
        }
    }

    public func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshStatus()
        } catch {
            statusMessage = "Could not update Login Item: \(error.localizedDescription)"
            refreshStatus()
        }
    }
}
