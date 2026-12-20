#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${ROOT_DIR}/scripts/common-swift.sh"

cd "${ROOT_DIR}"

# Prefer native `swift test` when Xcode / healthy SwiftPM toolchain is active.
if xcode-select -p 2>/dev/null | grep -q "Xcode.app"; then
    echo "==> Running swift test via Xcode toolchain..."
    swift test
    exit 0
fi

echo "==> Running TaskBossCore test suite via swiftc..."
setup_swift_flags

BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/taskboss-test.XXXXXX")"
cleanup() {
    rm -rf "${BUILD_DIR}"
    cleanup_swift_vfs
}
trap cleanup EXIT

# 1. Build TaskBossCore module
swiftc -parse-as-library \
    -target arm64-apple-macosx14.0 \
    ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"} \
    -enable-testing \
    -module-name TaskBossCore \
    -emit-module -emit-module-path "${BUILD_DIR}/TaskBossCore.swiftmodule" \
    -emit-library -o "${BUILD_DIR}/libTaskBossCore.dylib" \
    -Xlinker -install_name -Xlinker "@rpath/libTaskBossCore.dylib" \
    Sources/TaskBossCore/*.swift

# 2. Build lightweight XCTest-compatible shim so Tests/TaskBossCoreTests/*.swift run verbatim
cat > "${BUILD_DIR}/XCTestShim.swift" <<'EOF'
import Foundation

public struct XCTestUnwrapError: Error, CustomStringConvertible {
    public let description: String
}

public final class TestFailureTracker: @unchecked Sendable {
    public static let shared = TestFailureTracker()
    public var failures: [String] = []
    public func record(_ message: String, file: StaticString, line: UInt) {
        let entry = "\(file):\(line): \(message)"
        failures.append(entry)
        fputs("  FAIL: \(entry)\n", stderr)
    }
}

open class XCTestCase {
    public required init() {}
}

public func XCTUnwrap<T>(_ expr: @autoclosure () throws -> T?, _ message: String = "Expected non-nil value", file: StaticString = #file, line: UInt = #line) throws -> T {
    guard let val = try expr() else {
        TestFailureTracker.shared.record(message, file: file, line: line)
        throw XCTestUnwrapError(description: message)
    }
    return val
}

public func XCTAssertTrue(_ expr: @autoclosure () -> Bool, _ message: String = "Expected true", file: StaticString = #file, line: UInt = #line) {
    if !expr() { TestFailureTracker.shared.record(message, file: file, line: line) }
}

public func XCTAssertFalse(_ expr: @autoclosure () -> Bool, _ message: String = "Expected false", file: StaticString = #file, line: UInt = #line) {
    if expr() { TestFailureTracker.shared.record(message, file: file, line: line) }
}

public func XCTAssertNil<T>(_ expr: @autoclosure () -> T?, _ message: String = "Expected nil", file: StaticString = #file, line: UInt = #line) {
    if let val = expr() { TestFailureTracker.shared.record("\(message), got \(val)", file: file, line: line) }
}

public func XCTAssertNotNil<T>(_ expr: @autoclosure () -> T?, _ message: String = "Expected non-nil", file: StaticString = #file, line: UInt = #line) {
    if expr() == nil { TestFailureTracker.shared.record(message, file: file, line: line) }
}

public func XCTAssertEqual<T: Equatable>(_ a: @autoclosure () -> T, _ b: @autoclosure () -> T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    let lhs = a(); let rhs = b()
    if lhs != rhs {
        TestFailureTracker.shared.record("XCTAssertEqual failed: (\(lhs)) != (\(rhs)) \(message)", file: file, line: line)
    }
}

public func XCTAssertEqual(_ a: @autoclosure () -> Double, _ b: @autoclosure () -> Double, accuracy: Double, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    let lhs = a(); let rhs = b()
    if abs(lhs - rhs) > accuracy {
        TestFailureTracker.shared.record("XCTAssertEqual failed: (\(lhs)) != (\(rhs)) +/- \(accuracy) \(message)", file: file, line: line)
    }
}

public func XCTAssertGreaterThan<T: Comparable>(_ a: @autoclosure () -> T, _ b: @autoclosure () -> T, _ message: String = "", file: StaticString = #file, line: UInt = #line) {
    let lhs = a(); let rhs = b()
    if !(lhs > rhs) {
        TestFailureTracker.shared.record("XCTAssertGreaterThan failed: (\(lhs)) <= (\(rhs)) \(message)", file: file, line: line)
    }
}
EOF

swiftc -parse-as-library \
    -target arm64-apple-macosx14.0 \
    ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"} \
    -module-name XCTest \
    -emit-module -emit-module-path "${BUILD_DIR}/XCTest.swiftmodule" \
    -emit-library -o "${BUILD_DIR}/libXCTest.dylib" \
    -Xlinker -install_name -Xlinker "@rpath/libXCTest.dylib" \
    "${BUILD_DIR}/XCTestShim.swift"

# 3. Compile test runner executing every test case across all suites
cat > "${BUILD_DIR}/main.swift" <<'EOF'
import Foundation
import XCTest

@MainActor
func runAllTests() throws {
    let cases: [(String, () throws -> Void)] = [
        ("MarkdownTaskStoreTests.testParsesGFMCheckboxesAndPreservesStructure", { MarkdownTaskStoreTests().testParsesGFMCheckboxesAndPreservesStructure() }),
        ("MarkdownTaskStoreTests.testToggleAndAppendPreservesNonTaskLines", { MarkdownTaskStoreTests().testToggleAndAppendPreservesNonTaskLines() }),
        ("MarkdownTaskStoreTests.testIgnoresEmptyOrMalformedCheckboxes", { MarkdownTaskStoreTests().testIgnoresEmptyOrMalformedCheckboxes() }),
        ("MarkdownTaskStoreTests.testRemoveTask", { MarkdownTaskStoreTests().testRemoveTask() }),
        ("MarkdownTaskStoreTests.testPreservesCRLFLineEndings", { MarkdownTaskStoreTests().testPreservesCRLFLineEndings() }),
        ("MarkdownTaskStoreTests.testSanitizesMultilineAndControlCharacterInjection", { MarkdownTaskStoreTests().testSanitizesMultilineAndControlCharacterInjection() }),
        ("MarkdownTaskStoreTests.testReconcilesShiftedLineIndexWithoutMarkingWrongTask", { try MarkdownTaskStoreTests().testReconcilesShiftedLineIndexWithoutMarkingWrongTask() }),
        ("MarkdownTaskStoreTests.testEnforcesMaxFileSizeGuard", { try MarkdownTaskStoreTests().testEnforcesMaxFileSizeGuard() }),
        ("MarkdownTaskStoreTests.testStoreCreatesStarterFileAndPersistsChanges", { try MarkdownTaskStoreTests().testStoreCreatesStarterFileAndPersistsChanges() }),
        ("MarkdownTaskStoreTests.testStoreReloadsExternalFileEdits", { try MarkdownTaskStoreTests().testStoreReloadsExternalFileEdits() }),
        ("TimerEngineTests.testStartTickAndExpire", { TimerEngineTests().testStartTickAndExpire() }),
        ("TimerEngineTests.testPauseAndResumePreservesRemainingTime", { TimerEngineTests().testPauseAndResumePreservesRemainingTime() }),
        ("TimerEngineTests.testExtendRunningAndPausedTimerAddsMinutesWithoutResetting", { TimerEngineTests().testExtendRunningAndPausedTimerAddsMinutesWithoutResetting() }),
        ("TimerEngineTests.testSnooze10And30MinutesFromExpiredState", { TimerEngineTests().testSnooze10And30MinutesFromExpiredState() }),
        ("TimerEngineTests.testTimerFormatterFormattingAndTruncation", { TimerEngineTests().testTimerFormatterFormattingAndTruncation() }),
        ("WakeEventMonitorTests.testRespectsConfigurableTriggerFlags", { WakeEventMonitorTests().testRespectsConfigurableTriggerFlags() }),
        ("WakeEventMonitorTests.testCooldownDebouncesRapidMultiNotificationWakeStorm", { WakeEventMonitorTests().testCooldownDebouncesRapidMultiNotificationWakeStorm() }),
        ("FocusModeDetectorTests.testDetectsActiveFocusAssertion", { FocusModeDetectorTests().testDetectsActiveFocusAssertion() }),
        ("FocusModeDetectorTests.testDetectsInactiveWhenAssertionRecordsEmpty", { FocusModeDetectorTests().testDetectsInactiveWhenAssertionRecordsEmpty() }),
        ("FocusModeDetectorTests.testHandlesMalformedJSONSafely", { FocusModeDetectorTests().testHandlesMalformedJSONSafely() }),
        ("FocusModeDetectorTests.testReadsAssertionsFromCustomFilePath", { try FocusModeDetectorTests().testReadsAssertionsFromCustomFilePath() }),
        ("ChimeAndSettingsTests.testSynthesizedChimeIsValidNonSilentWAV", { ChimeAndSettingsTests().testSynthesizedChimeIsValidNonSilentWAV() }),
        ("ChimeAndSettingsTests.testChimeRespectsDoNotDisturbSetting", { ChimeAndSettingsTests().testChimeRespectsDoNotDisturbSetting() }),
        ("ChimeAndSettingsTests.testSettingsPersistenceRoundTrip", { ChimeAndSettingsTests().testSettingsPersistenceRoundTrip() }),
        ("PersistentTaskStoreTests.testDefaultsIncludeGamingAndBrowsing", { PersistentTaskStoreTests().testDefaultsIncludeGamingAndBrowsing() }),
        ("PersistentTaskStoreTests.testActivitySettingsDefaultWithNoSavedList", { try PersistentTaskStoreTests().testActivitySettingsDefaultWithNoSavedList() }),
        ("PersistentTaskStoreTests.testLoadLegacySettings", { try PersistentTaskStoreTests().testLoadLegacySettings() }),
        ("PersistentTaskStoreTests.testEditedActivitiesRoundTrip", { try PersistentTaskStoreTests().testEditedActivitiesRoundTrip() }),
        ("PersistentTaskStoreTests.testRenamingKeepsHistory", { try PersistentTaskStoreTests().testRenamingKeepsHistory() }),
        ("PersistentTaskStoreTests.testRemovalKeepsLogDataForRestoredActivity", { try PersistentTaskStoreTests().testRemovalKeepsLogDataForRestoredActivity() }),
        ("PersistentTaskStoreTests.testRolling7DayWindowBoundaryClampingAndFormatting", { PersistentTaskStoreTests().testRolling7DayWindowBoundaryClampingAndFormatting() }),
        ("PersistentTaskStoreTests.testTimerEngineRecordsClampedActiveSegmentsOnly", { PersistentTaskStoreTests().testTimerEngineRecordsClampedActiveSegmentsOnly() }),
        ("MarkdownTaskStoreTests.testRemoveAllTasksKeepsHeadingsAndNotes", { MarkdownTaskStoreTests().testRemoveAllTasksKeepsHeadingsAndNotes() }),
        ("MarkdownTaskStoreTests.testStoreClearAllTasksPersists", { try MarkdownTaskStoreTests().testStoreClearAllTasksPersists() }),
        ("TimerEngineTests.testShortenRunningAndPausedTimer", { TimerEngineTests().testShortenRunningAndPausedTimer() }),
        ("TimerEngineTests.testSwitchTaskKeepsRemainingTime", { TimerEngineTests().testSwitchTaskKeepsRemainingTime() }),
        ("DailyResetTests.testBoundariesAroundFourAM", { DailyResetTests().testBoundariesAroundFourAM() }),
        ("DailyResetTests.testIsResetDue", { DailyResetTests().testIsResetDue() }),
        ("ChimeAndSettingsTests.testDailyClearSettingsPersist", { ChimeAndSettingsTests().testDailyClearSettingsPersist() }),
        ("UpdateMonitorTests.testBuildInfoIdentityPrefersCommit", { UpdateMonitorTests().testBuildInfoIdentityPrefersCommit() }),
        ("UpdateMonitorTests.testDetectsStagedUpdateOnlyWhenDifferent", { try UpdateMonitorTests().testDetectsStagedUpdateOnlyWhenDifferent() }),
        ("UpdateMonitorTests.testInstallScriptSwapsStagedBuildIntoPlace", { try UpdateMonitorTests().testInstallScriptSwapsStagedBuildIntoPlace() }),
        ("UpdateMonitorTests.testInstallScriptKeepsInstalledAppWhenStagedBuildMissing", { try UpdateMonitorTests().testInstallScriptKeepsInstalledAppWhenStagedBuildMissing() }),
        ("WeeklyNoteTests.testParsesOpenTasksAndSkipsDroppedAndClaudeSections", { WeeklyNoteTests().testParsesOpenTasksAndSkipsDroppedAndClaudeSections() }),
        ("WeeklyNoteTests.testSuggestionsPreferDueThenGoalsThenSpreadAcrossSections", { WeeklyNoteTests().testSuggestionsPreferDueThenGoalsThenSpreadAcrossSections() }),
        ("WeeklyNoteTests.testStripsObsidianCommentsFromTitles", { WeeklyNoteTests().testStripsObsidianCommentsFromTitles() }),
        ("WeeklyNoteTests.testSuggestReturnsFewerWhenNoteIsSmall", { WeeklyNoteTests().testSuggestReturnsFewerWhenNoteIsSmall() }),
        ("WeeklyNoteTests.testLocatorBuildsQuarterFolderAndMondayName", { WeeklyNoteTests().testLocatorBuildsQuarterFolderAndMondayName() }),
        ("WeeklyNoteTests.testLocatorFallsBackToLastWeeksNote", { try WeeklyNoteTests().testLocatorFallsBackToLastWeeksNote() }),
        ("WeeklyNoteTests.testFirstPromptOfDayUsesFourAMBoundary", { WeeklyNoteTests().testFirstPromptOfDayUsesFourAMBoundary() }),
        ("WeeklyNoteTests.testWeeklyNoteSettingsPersist", { WeeklyNoteTests().testWeeklyNoteSettingsPersist() }),
    ]

    var passed = 0
    for (name, body) in cases {
        let beforeCount = TestFailureTracker.shared.failures.count
        do {
            try body()
        } catch {
            TestFailureTracker.shared.record("Uncaught error in \(name): \(error)", file: #file, line: #line)
        }
        if TestFailureTracker.shared.failures.count == beforeCount {
            print("  PASS: \(name)")
            passed += 1
        }
    }

    let total = cases.count
    let failed = total - passed
    print("\nExecuted \(total) tests: \(passed) passed, \(failed) failed.")
    if failed > 0 {
        exit(1)
    }
}

try MainActor.assumeIsolated {
    try runAllTests()
}
EOF

swiftc \
    -target arm64-apple-macosx14.0 \
    ${SWIFT_EXTRA_FLAGS[@]+"${SWIFT_EXTRA_FLAGS[@]}"} \
    -I "${BUILD_DIR}" \
    -L "${BUILD_DIR}" \
    -lTaskBossCore -lXCTest \
    -Xlinker -rpath -Xlinker "${BUILD_DIR}" \
    Tests/TaskBossCoreTests/*.swift \
    "${BUILD_DIR}/main.swift" \
    -o "${BUILD_DIR}/TaskBossTestRunner"

"${BUILD_DIR}/TaskBossTestRunner"
