import Foundation
import XCTest
@testable import TaskBossCore

private struct StubFocusDetector: FocusModeDetecting {
    let status: FocusModeStatus
    func focusStatus() -> FocusModeStatus { status }
}

final class ChimeAndSettingsTests: XCTestCase {
    func testSynthesizedChimeIsValidNonSilentWAV() {
        let wav = ChimeWaveGenerator.generateGentleChimeWAV()
        XCTAssertGreaterThan(wav.count, 44)

        let riff = String(data: wav.subdata(in: 0..<4), encoding: .ascii)
        let wave = String(data: wav.subdata(in: 8..<12), encoding: .ascii)
        let dataTag = String(data: wav.subdata(in: 36..<40), encoding: .ascii)
        XCTAssertEqual(riff, "RIFF")
        XCTAssertEqual(wave, "WAVE")
        XCTAssertEqual(dataTag, "data")

        let sampleBytes = wav.subdata(in: 44..<min(wav.count, 4044))
        XCTAssertTrue(sampleBytes.contains { $0 != 0 })
    }

    @MainActor
    func testChimeRespectsDoNotDisturbSetting() {
        let dndOnPlayer = ChimePlayer(focusDetector: StubFocusDetector(status: .active))
        XCTAssertFalse(dndOnPlayer.shouldPlayChime(playEnabled: true, respectDoNotDisturb: true))
        XCTAssertTrue(dndOnPlayer.shouldPlayChime(playEnabled: true, respectDoNotDisturb: false))
        XCTAssertFalse(dndOnPlayer.shouldPlayChime(playEnabled: false, respectDoNotDisturb: false))

        let dndOffPlayer = ChimePlayer(focusDetector: StubFocusDetector(status: .inactive))
        XCTAssertTrue(dndOffPlayer.shouldPlayChime(playEnabled: true, respectDoNotDisturb: true))

        // When TCC permission is missing, don't silently mute chimes
        let permPlayer = ChimePlayer(focusDetector: StubFocusDetector(status: .permissionRequired))
        XCTAssertTrue(permPlayer.shouldPlayChime(playEnabled: true, respectDoNotDisturb: true))
    }

    @MainActor
    func testSettingsPersistenceRoundTrip() {
        let suiteName = "taskboss.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let s1 = AppSettings(defaults: defaults)
        XCTAssertTrue(s1.triggerOnScreenWake)
        XCTAssertTrue(s1.triggerOnSystemWake)
        XCTAssertTrue(s1.triggerOnUnlock)
        XCTAssertTrue(s1.respectDoNotDisturb)
        XCTAssertEqual(s1.defaultPresetMinutes, 25)

        s1.markdownFilePath = "/tmp/custom-tasks.md"
        s1.triggerOnScreenWake = false
        s1.defaultPresetMinutes = 45
        s1.chimeVolume = 0.8

        let s2 = AppSettings(defaults: defaults)
        XCTAssertEqual(s2.markdownFilePath, "/tmp/custom-tasks.md")
        XCTAssertFalse(s2.triggerOnScreenWake)
        XCTAssertEqual(s2.defaultPresetMinutes, 45)
        XCTAssertEqual(s2.chimeVolume, 0.8, accuracy: 0.001)
    }

    @MainActor
    func testDailyClearSettingsPersist() {
        let suiteName = "taskboss.settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let s1 = AppSettings(defaults: defaults)
        XCTAssertTrue(s1.autoClearTasksDaily)
        XCTAssertNil(s1.lastTaskClearDate)

        let stamp = Date(timeIntervalSince1970: 1_800_000_000)
        s1.autoClearTasksDaily = false
        s1.lastTaskClearDate = stamp

        let s2 = AppSettings(defaults: defaults)
        XCTAssertFalse(s2.autoClearTasksDaily)
        XCTAssertEqual(s2.lastTaskClearDate, stamp)
    }
}
