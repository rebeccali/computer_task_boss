import Foundation

public protocol FocusModeDetecting: Sendable {
    func isDoNotDisturbActive() -> Bool
}

/// Detects whether macOS Focus / Do Not Disturb is currently enabled.
public struct SystemFocusModeDetector: FocusModeDetecting {
    private let assertionsFileURL: URL

    public init(assertionsFileURL: URL? = nil) {
        if let assertionsFileURL {
            self.assertionsFileURL = assertionsFileURL
        } else {
            self.assertionsFileURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
        }
    }

    public func isDoNotDisturbActive() -> Bool {
        if let data = try? Data(contentsOf: assertionsFileURL) {
            return Self.parseAssertionsJSON(data)
        }
        return checkLegacyNotificationCenterPlist()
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

    private func checkLegacyNotificationCenterPlist() -> Bool {
        let byHostDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/ByHost")
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: byHostDir,
            includingPropertiesForKeys: nil
        ) else {
            return false
        }

        for file in files where file.lastPathComponent.hasPrefix("com.apple.notificationcenterui.") && file.pathExtension == "plist" {
            if let dict = NSDictionary(contentsOf: file) as? [String: Any],
               let dnd = dict["doNotDisturb"] as? Bool,
               dnd {
                return true
            }
        }
        return false
    }
}
