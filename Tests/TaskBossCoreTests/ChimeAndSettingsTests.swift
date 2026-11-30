import Foundation
import XCTest
@testable import TaskBossCore

private struct StubFocusDetector: FocusModeDetecting {
    let active: Bool
    func isDoNotDisturbActive() -> Bool { active }
}

final class ChimeAndSettingsTests: XCTestCase {
    func testSynthesizedChimeIsValidNonSilentWAV() {
        let wav = ChimeWaveGenerator.generateGentleChimeWAV()
        XCTAssertGreaterThan(wav.count, 44)

        // Verify RIFF / WAVE header signatures
        let riff = String(data: wav.subdata(in: 0..<4), encoding: .ascii)
        let wave = String(data: wav.subdata(in: 8..<12), encoding: .ascii)
        let dataTag = String(data: wav.subdata(in: 36..<40), encoding: .ascii)
        XCTAssertEqual(riff, "RIFF")
        XCTAssertEqual(wave, "WAVE")
        XCTAssertEqual(dataTag, "data")

        // Verify audio samples contain non-zero waveform data
        let sampleBytes = wav.subdata(in: 44..<min(wav.count, 4044))
        XCTAssertTrue(sampleBytes.contains { $0 != 0 })
    }

    @MainActor
    func testChimeRespectsDoNotDisturbSetting() {
        let dndOnPlayer = ChimePlayer(focusDetector: StubFocusDetector(active: true))
        XCTAssertFalse(dndOnPlayer.shouldPlayChime(playEnabled: true, respectDoNotDisturb: true))
        XCTAssertTrue(dndOnPlayer.shouldPlayChime(playEnabled: true, respectDoNotDisturb: false))
        XCTAssertFalse(dndOnPlayer.shouldPlayChime(playEnabled: false, respectDoNotDisturb: false))

        let dndOffPlayer = ChimePlayer(focusDetector: StubFocusDetector(active: false))
        XCTAssertTrue(dndOffPlayer.shouldPlayChime(playEnabled: true, respectDoNotDisturb: true))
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
}
