import Foundation
import XCTest
@testable import TaskBossCore

final class UpdateMonitorTests: XCTestCase {
    private func makeTempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("taskboss-update-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Writes a minimal fake .app bundle with the given version info and a marker file.
    private func makeFakeApp(at url: URL, version: String, build: String, buildID: String?, marker: String) throws {
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        var info: [String: Any] = ["CFBundleShortVersionString": version, "CFBundleVersion": build]
        if let buildID { info[AppBuildInfo.buildIDKey] = buildID }
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        try marker.write(to: contents.appendingPathComponent("marker.txt"), atomically: true, encoding: .utf8)
    }

    func testBuildInfoIdentityPrefersCommit() {
        let a = AppBuildInfo(version: "1.0.0", build: "5", buildID: "abc1234def")
        let b = AppBuildInfo(version: "1.0.0", build: "6", buildID: "abc1234def")
        XCTAssertEqual(a.identity, b.identity)
        XCTAssertEqual(a.displayLabel, "1.0.0 (abc1234)")

        let noCommit = AppBuildInfo(version: "1.0.0", build: "7", buildID: "")
        XCTAssertNil(noCommit.buildID)
        XCTAssertEqual(noCommit.identity, "1.0.0+7")
        XCTAssertEqual(noCommit.displayLabel, "1.0.0 (7)")

        XCTAssertNil(AppBuildInfo(infoDictionary: ["CFBundleVersion": "1"]))
    }

    @MainActor
    func testDetectsStagedUpdateOnlyWhenDifferent() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let staged = dir.appendingPathComponent("Task Boss.app")
        let current = AppBuildInfo(version: "1.0.0", build: "1", buildID: "aaaaaaa")

        let monitor = UpdateMonitor(current: current, stagedAppURL: staged)
        XCTAssertNil(monitor.pendingUpdate, "No staged build yet")

        try makeFakeApp(at: staged, version: "1.0.0", build: "2", buildID: "aaaaaaa", marker: "same")
        monitor.refresh()
        XCTAssertNil(monitor.pendingUpdate, "Same commit is not an update")

        try FileManager.default.removeItem(at: staged)
        try makeFakeApp(at: staged, version: "1.0.0", build: "3", buildID: "bbbbbbb", marker: "new")
        monitor.refresh()
        XCTAssertEqual(monitor.pendingUpdate?.buildID, "bbbbbbb")

        try FileManager.default.removeItem(at: staged)
        monitor.refresh()
        XCTAssertNil(monitor.pendingUpdate, "Update clears once the staged build is gone")

        let unknownCurrent = UpdateMonitor(current: nil, stagedAppURL: staged)
        XCTAssertNil(unknownCurrent.pendingUpdate)
    }

    @MainActor
    func testInstallScriptSwapsStagedBuildIntoPlace() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let staged = dir.appendingPathComponent("staging/Task Boss.app")
        let installed = dir.appendingPathComponent("Applications/Task Boss.app")
        try makeFakeApp(at: installed, version: "1.0.0", build: "1", buildID: "old", marker: "old")
        try makeFakeApp(at: staged, version: "1.0.0", build: "2", buildID: "new", marker: "new")

        let monitor = UpdateMonitor(current: AppBuildInfo(appBundleURL: installed), stagedAppURL: staged)
        XCTAssertEqual(monitor.pendingUpdate?.buildID, "new")

        // A PID that cannot exist, so the script doesn't wait; "true" stands in for `open`.
        let process = monitor.makeInstallProcess(waitForPID: 999_999, installedAppURL: installed, relaunchCommand: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)

        let marker = try String(contentsOf: installed.appendingPathComponent("Contents/marker.txt"), encoding: .utf8)
        XCTAssertEqual(marker, "new")
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path), "Staged copy is removed after install")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Applications/.Task Boss.app.old").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Applications/.Task Boss.app.new").path))

        monitor.refresh()
        XCTAssertNil(monitor.pendingUpdate)
    }

    @MainActor
    func testInstallScriptKeepsInstalledAppWhenStagedBuildMissing() throws {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let staged = dir.appendingPathComponent("staging/Task Boss.app")
        let installed = dir.appendingPathComponent("Applications/Task Boss.app")
        try makeFakeApp(at: installed, version: "1.0.0", build: "1", buildID: "old", marker: "old")

        let monitor = UpdateMonitor(current: nil, stagedAppURL: staged)
        let process = monitor.makeInstallProcess(waitForPID: 999_999, installedAppURL: installed, relaunchCommand: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()

        let marker = try String(contentsOf: installed.appendingPathComponent("Contents/marker.txt"), encoding: .utf8)
        XCTAssertEqual(marker, "old")
    }
}
