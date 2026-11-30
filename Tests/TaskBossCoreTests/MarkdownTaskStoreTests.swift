import Foundation
import XCTest
@testable import TaskBossCore

final class MarkdownTaskStoreTests: XCTestCase {
    func testParsesGFMCheckboxesAndPreservesStructure() {
        let md = """
        # Daily Plan

        Intro note that should stay untouched.

        ## Morning
        - [ ] Review architecture PR
        * [x] Sync with design team
          + [X] Nested completed item

        ## Afternoon
        - [ ] Ship v1.0 release
        """

        let doc = MarkdownTaskDocument(markdown: md)
        XCTAssertEqual(doc.tasks.count, 4)
        XCTAssertEqual(doc.incompleteTasks.count, 2)
        XCTAssertEqual(doc.completedTasks.count, 2)

        XCTAssertEqual(doc.tasks[0].title, "Review architecture PR")
        XCTAssertEqual(doc.tasks[0].section, "Morning")
        XCTAssertFalse(doc.tasks[0].isCompleted)

        XCTAssertEqual(doc.tasks[1].title, "Sync with design team")
        XCTAssertEqual(doc.tasks[1].bullet, "*")
        XCTAssertTrue(doc.tasks[1].isCompleted)

        XCTAssertEqual(doc.tasks[2].indent, "  ")
        XCTAssertEqual(doc.tasks[2].bullet, "+")
        XCTAssertTrue(doc.tasks[2].isCompleted)

        XCTAssertEqual(doc.tasks[3].section, "Afternoon")
        XCTAssertEqual(doc.serialize(), md)
    }

    func testToggleAndAppendPreservesNonTaskLines() {
        let md = "# Work\n\nSome context.\n\n- [ ] First task\n- [x] Second task\n\nFooter note.\n"
        var doc = MarkdownTaskDocument(markdown: md)

        let toggled = doc.toggleCompleted(at: 4)
        XCTAssertEqual(toggled, true)

        let added = doc.appendTask(title: "  Third task  ")
        XCTAssertEqual(added?.title, "Third task")
        XCTAssertEqual(added?.isCompleted, false)

        let expected = "# Work\n\nSome context.\n\n- [x] First task\n- [x] Second task\n- [ ] Third task\n\nFooter note.\n"
        XCTAssertEqual(doc.serialize(), expected)
    }

    func testIgnoresEmptyOrMalformedCheckboxes() {
        let md = """
        - [ ]
        - [ ]   
        - [] Missing space
        - [z] Invalid mark
        - Normal bullet
        - [ ] Valid task
        """
        let doc = MarkdownTaskDocument(markdown: md)
        XCTAssertEqual(doc.tasks.count, 1)
        XCTAssertEqual(doc.tasks.first?.title, "Valid task")
    }

    func testRemoveTask() {
        var doc = MarkdownTaskDocument(markdown: "- [ ] One\n- [ ] Two\n")
        XCTAssertTrue(doc.removeTask(at: 0))
        XCTAssertEqual(doc.tasks.count, 1)
        XCTAssertEqual(doc.tasks[0].title, "Two")
        XCTAssertFalse(doc.removeTask(at: 99))
    }

    @MainActor
    func testStoreCreatesStarterFileAndPersistsChanges() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("taskboss-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mdURL = tempDir.appendingPathComponent("tasks.md")
        let store = MarkdownTaskStore(fileURL: mdURL, createIfMissing: true, startWatching: false)

        XCTAssertTrue(FileManager.default.fileExists(atPath: mdURL.path))
        XCTAssertEqual(store.incompleteTasks.count, 3)

        let created = store.addTask(title: "Write release notes")
        XCTAssertNotNil(created)
        XCTAssertEqual(store.incompleteTasks.count, 4)

        if let first = store.incompleteTasks.first {
            let newState = store.toggleTask(first)
            XCTAssertEqual(newState, true)
            XCTAssertEqual(store.completedTasks.count, 1)
            XCTAssertEqual(store.incompleteTasks.count, 3)
        }

        // Reload in a fresh store to verify disk persistence
        let reloaded = MarkdownTaskStore(fileURL: mdURL, createIfMissing: false, startWatching: false)
        XCTAssertEqual(reloaded.tasks.count, 4)
        XCTAssertEqual(reloaded.completedTasks.count, 1)
        XCTAssertTrue(reloaded.incompleteTasks.contains { $0.title == "Write release notes" })
    }

    @MainActor
    func testStoreReloadsExternalFileEdits() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("taskboss-ext-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mdURL = tempDir.appendingPathComponent("tasks.md")
        let store = MarkdownTaskStore(fileURL: mdURL, createIfMissing: true, startWatching: false)
        XCTAssertEqual(store.tasks.count, 3)

        try "# Updated Externally\n- [ ] External task A\n- [x] External task B\n"
            .write(to: mdURL, atomically: true, encoding: .utf8)

        store.load()
        XCTAssertEqual(store.tasks.count, 2)
        XCTAssertEqual(store.incompleteTasks.first?.title, "External task A")
        XCTAssertEqual(store.completedTasks.first?.title, "External task B")
    }
}
