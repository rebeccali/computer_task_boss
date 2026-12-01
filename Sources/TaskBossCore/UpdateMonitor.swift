import Combine
import Foundation

/// Version identity of a Task Boss.app bundle, read from its Info.plist.
public struct AppBuildInfo: Equatable, Sendable {
    public static let buildIDKey = "TaskBossBuildID"

    public let version: String
    public let build: String
    /// Git commit the bundle was built from (set by scripts/build-app.sh), if known.
    public let buildID: String?

    public init(version: String, build: String, buildID: String?) {
        self.version = version
        self.build = build
        self.buildID = (buildID?.isEmpty ?? true) ? nil : buildID
    }

    public init?(infoDictionary: [String: Any]?) {
        guard let info = infoDictionary,
              let version = info["CFBundleShortVersionString"] as? String,
              let build = info["CFBundleVersion"] as? String
        else { return nil }
        self.init(version: version, build: build, buildID: info[Self.buildIDKey] as? String)
    }

    /// Reads `Contents/Info.plist` directly (not via `Bundle`, which caches stale info per path).
    public init?(appBundleURL: URL) {
        let plistURL = appBundleURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        self.init(infoDictionary: plist)
    }

    /// What two builds are compared on: the commit when known, otherwise version + build number.
    public var identity: String {
        buildID ?? "\(version)+\(build)"
    }

    /// Short label for UI, e.g. "1.0.0 (a1b2c3d)".
    public var displayLabel: String {
        if let buildID {
            return "\(version) (\(buildID.prefix(7)))"
        }
        return "\(version) (\(build))"
    }
}

/// Watches for a new build staged by CI (scripts/stage-update.sh) and installs it on request.
///
/// CI copies a launch-checked build to `stagedAppURL` instead of replacing the running app.
/// The menu bar shows "Update ready" when that build differs from the running one, and Restart
/// hands off to a small shell script that waits for this process to exit, swaps the bundle in, and reopens it.
@MainActor
public final class UpdateMonitor: ObservableObject {
    @Published public private(set) var pendingUpdate: AppBuildInfo?

    public let current: AppBuildInfo?
    public let stagedAppURL: URL

    public nonisolated static var defaultStagingDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return appSupport
            .appendingPathComponent("TaskBoss", isDirectory: true)
            .appendingPathComponent("PendingUpdate", isDirectory: true)
    }

    public nonisolated static var defaultStagedAppURL: URL {
        defaultStagingDirectory.appendingPathComponent("Task Boss.app", isDirectory: true)
    }

    public init(current: AppBuildInfo?, stagedAppURL: URL = UpdateMonitor.defaultStagedAppURL) {
        self.current = current
        self.stagedAppURL = stagedAppURL
        refresh()
    }

    /// Re-reads the staged bundle. Cheap: one small plist read.
    public func refresh() {
        let next = Self.pendingUpdate(current: current, stagedAppURL: stagedAppURL)
        if next != pendingUpdate {
            pendingUpdate = next
        }
    }

    public nonisolated static func pendingUpdate(current: AppBuildInfo?, stagedAppURL: URL) -> AppBuildInfo? {
        guard let current,
              let staged = AppBuildInfo(appBundleURL: stagedAppURL),
              staged.identity != current.identity
        else { return nil }
        return staged
    }

    /// Builds (but does not run) the process that installs the staged update into `installedAppURL`
    /// once `waitForPID` exits, then relaunches it with `relaunchCommand`.
    public func makeInstallProcess(
        waitForPID: Int32,
        installedAppURL: URL,
        relaunchCommand: String = "/usr/bin/open"
    ) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", Self.installScript, "taskboss-update",
            String(waitForPID), stagedAppURL.path, installedAppURL.path, relaunchCommand,
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }

    /// $1 = PID to wait for, $2 = staged app, $3 = installed app, $4 = relaunch command.
    /// On any failure the previously installed app is kept (or put back) and relaunched.
    public nonisolated static let installScript = #"""
    pid="$1"; staged="$2"; target="$3"; relaunch="$4"
    i=0
    while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 150 ]; do sleep 0.1; i=$((i+1)); done
    dir=$(dirname "$target"); base=$(basename "$target")
    new="$dir/.$base.new"; old="$dir/.$base.old"
    rm -rf "$new" "$old"
    if [ -d "$staged" ] && cp -R "$staged" "$new"; then
        if [ ! -e "$target" ] || mv "$target" "$old"; then
            if mv "$new" "$target"; then
                rm -rf "$old" "$staged"
            else
                [ -e "$old" ] && mv "$old" "$target"
            fi
        fi
    fi
    rm -rf "$new"
    "$relaunch" "$target"
    exit 0
    """#
}
