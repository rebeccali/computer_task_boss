import Foundation
import XCTest
@testable import TaskBossCore

final class FocusModeDetectorTests: XCTestCase {
    func testDetectsActiveFocusAssertion() {
        let json = """
        {
          "data": [
            {
              "storeAssertionRecords": [
                {
                  "assertionDetails": {
                    "assertionDetailsModeIdentifier": "com.apple.donotdisturb.mode.default"
                  }
                }
              ]
            }
          ]
        }
        """.data(using: .utf8)!

        XCTAssertTrue(SystemFocusModeDetector.parseAssertionsJSON(json))
    }

    func testDetectsInactiveWhenAssertionRecordsEmpty() {
        let json = """
        {
          "data": [
            {
              "storeAssertionRecords": []
            }
          ]
        }
        """.data(using: .utf8)!

        XCTAssertFalse(SystemFocusModeDetector.parseAssertionsJSON(json))
    }

    func testHandlesMalformedJSONSafely() {
        let bad = Data("not valid json".utf8)
        XCTAssertFalse(SystemFocusModeDetector.parseAssertionsJSON(bad))
    }

    func testReadsAssertionsFromCustomFilePath() throws {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("assertions-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let activeJSON = """
        {"data":[{"storeAssertionRecords":[{"id":"focus-1"}]}]}
        """
        try activeJSON.write(to: tempFile, atomically: true, encoding: .utf8)

        let detector = SystemFocusModeDetector(assertionsFileURL: tempFile)
        XCTAssertTrue(detector.isDoNotDisturbActive())
    }
}
