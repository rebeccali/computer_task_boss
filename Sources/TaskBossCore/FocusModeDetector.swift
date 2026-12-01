import Foundation

public enum FocusModeStatus: Equatable, Sendable {
    case active
    case inactive
    case permissionRequired
}

public protocol FocusModeDetecting: Sendable {
    func focusStatus() -> FocusModeStatus
    func isDoNotDisturbActive() -> Bool
}

public extension FocusModeDetecting {
    func isDoNotDisturbActive() -> Bool {
        focusStatus() == .active
    }
}

/// Detects whether macOS Focus / Do Not Disturb is currently enabled,
/// distinguishing between inactive and TCC permission-denied states.
public final class SystemFocusModeDetector: FocusModeDetecting, @unchecked Sendable {
    private let assertionsFileURL: URL
    private let lock = NSLock()
    private var liveNotificationState: Bool?
    private var observers: [NSObjectProtocol] = []

    public init(assertionsFileURL: URL? = nil, observeDistributedNotifications: Bool = true) {
        if let assertionsFileURL {
            self.assertionsFileURL = assertionsFileURL
        } else {
            self.assertionsFileURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
        }

        if observeDistributedNotifications {
            let center = DistributedNotificationCenter.default()
            let enabledObs = center.addObserver(
                forName: Notification.Name("_NSDoNotDisturbEnabledNotification"),
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.setLiveState(true)
            }
            let disabledObs = center.addObserver(
                forName: Notification.Name("_NSDoNotDisturbDisabledNotification"),
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.setLiveState(false)
            }
            self.observers = [enabledObs, disabledObs]
        }
    }

    deinit {
        let center = DistributedNotificationCenter.default()
        for observer in observers {
            center.removeObserver(observer)
        }
    }

    private func setLiveState(_ active: Bool) {
        lock.lock()
        liveNotificationState = active
        lock.unlock()
    }

    private func getLiveState() -> Bool? {
        lock.lock()
        defer { lock.unlock() }
        return liveNotificationState
    }

    public func focusStatus() -> FocusModeStatus {
        // 1. Primary: macOS 12+ Focus database
        do {
            let data = try Data(contentsOf: assertionsFileURL)
            return Self.parseAssertionsJSON(data) ? .active : .inactive
        } catch let error as NSError {
            let isPermissionDenied =
                (error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError) ||
                (error.domain == NSPOSIXErrorDomain && (error.code == Int(EPERM) || error.code == Int(EACCES)))

            // 2. Fallback: live distributed notification state if received during this session
            if let live = getLiveState() {
                return live ? .active : .inactive
            }

            // 3. Fallback: legacy NotificationCenter ByHost plist
            if let legacy = checkLegacyNotificationCenterPlist() {
                return legacy ? .active : .inactive
            }

            if isPermissionDenied {
                return .permissionRequired
            }
            return .inactive
        }
    }

    /// Parses macOS `~/Library/DoNotDisturb/DB/Assertions.json`.
    /// When any Focus / Do Not Disturb mode is active, `data[].storeAssertionRecords` is non-empty.
    public static func parseAssertionsJSON(_ data: Data) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = root["data"] as? [[String: Any]]
        else {
            return false
        }

        for entry in entries {
            if let records = entry["storeAssertionRecords"] as? [[String: Any]], !records.isEmpty {
                return true
            }
        }
        return false
    }

    private func checkLegacyNotificationCenterPlist() -> Bool? {
        let byHostDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/ByHost")
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: byHostDir,
            includingPropertiesForKeys: nil
        ) else {
            return nil
        }

        for file in files where file.lastPathComponent.hasPrefix("com.apple.notificationcenterui.") && file.pathExtension == "plist" {
            if let dict = NSDictionary(contentsOf: file) as? [String: Any],
               let dnd = dict["doNotDisturb"] as? Bool {
                return dnd
            }
        }
        return nil
    }
}
