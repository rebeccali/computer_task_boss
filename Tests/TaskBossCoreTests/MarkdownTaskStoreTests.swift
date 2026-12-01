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

    func testPreservesCRLFLineEndings() {
        let md = "# Tasks\r\n\r\n- [ ] Alpha\r\n- [ ] Beta\r\n"
        var doc = MarkdownTaskDocument(markdown: md)
        XCTAssertEqual(doc.lineEnding, "\r\n")

        _ = doc.toggleCompleted(at: 2)
        _ = doc.appendTask(title: "Gamma")

        let serialized = doc.serialize()
        XCTAssertEqual(serialized, "# Tasks\r\n\r\n- [x] Alpha\r\n- [ ] Beta\r\n- [ ] Gamma\r\n")
    }

    func testSanitizesMultilineAndControlCharacterInjection() {
        var doc = MarkdownTaskDocument(markdown: "# Tasks\n- [ ] Existing\n")
        let added = doc.appendTask(title: "Ship release\n- [ ] Injected\t\u{0007}task")
        XCTAssertEqual(added?.title, "Ship release - [ ] Injected task")
        XCTAssertEqual(doc.tasks.count, 2)
    }

    @MainActor
    func testReconcilesShiftedLineIndexWithoutMarkingWrongTask() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("taskboss-shift-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mdURL = tempDir.appendingPathComponent("tasks.md")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try "# Tasks\n- [ ] Write report\n- [ ] Send email\n".write(to: mdURL, atomically: true, encoding: .utf8)

        let store = MarkdownTaskStore(fileURL: mdURL, createIfMissing: false, startWatching: false)
        let activeTask = try XCTUnwrap(store.incompleteTasks.first)
        XCTAssertEqual(activeTask.id, "line-1")
        XCTAssertEqual(activeTask.title, "Write report")

        // External editor inserts two new tasks above "Write report", shifting it from line 1 -> line 3
        try "# Tasks\n- [ ] Urgent new task\n- [ ] Another new task\n- [ ] Write report\n- [ ] Send email\n"
            .write(to: mdURL, atomically: true, encoding: .utf8)
        store.load()

        // Completing using the stale ID ("line-1") + fallbackTitle ("Write report") MUST mark "Write report", NOT "Urgent new task"
        XCTAssertTrue(store.markCompleted(taskID: activeTask.id, fallbackTitle: activeTask.title))

        let urgent = store.tasks.first { $0.title == "Urgent new task" }
        let report = store.tasks.first { $0.title == "Write report" }
        XCTAssertEqual(urgent?.isCompleted, false)
        XCTAssertEqual(report?.isCompleted, true)
    }

    @MainActor
    func testEnforcesMaxFileSizeGuard() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("taskboss-size-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mdURL = tempDir.appendingPathComponent("huge.md")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let payload = String(repeating: "- [ ] Task line\n", count: 100)
        try payload.write(to: mdURL, atomically: true, encoding: .utf8)

        let store = MarkdownTaskStore(fileURL: mdURL, createIfMissing: false, startWatching: false, maxFileSizeBytes: 128)
        XCTAssertTrue(store.tasks.isEmpty)
        XCTAssertNotNil(store.lastError)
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

    func testRemoveAllTasksKeepsHeadingsAndNotes() {
        let md = "# Tasks\n\nKeep this note.\n\n- [ ] Open task\n- [x] Done task\n  - [ ] Nested task\n\n## Later\n- [ ] Another\n"
        var doc = MarkdownTaskDocument(markdown: md)

        XCTAssertEqual(doc.removeAllTasks(), 4)
        XCTAssertTrue(doc.tasks.isEmpty)
        XCTAssertEqual(doc.serialize(), "# Tasks\n\nKeep this note.\n\n## Later\n")

        // Nothing left to remove: no-op.
        XCTAssertEqual(doc.removeAllTasks(), 0)

        // Adding after a clear still works.
        XCTAssertEqual(doc.appendTask(title: "Fresh start")?.title, "Fresh start")
        XCTAssertEqual(doc.tasks.count, 1)
    }

    @MainActor
    func testStoreClearAllTasksPersists() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("taskboss-clear-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("tasks.md")

        let store = MarkdownTaskStore(fileURL: url, createIfMissing: true, startWatching: false)
        XCTAssertGreaterThan(store.tasks.count, 0)

        let removed = store.clearAllTasks()
        XCTAssertEqual(removed, 3)
        XCTAssertTrue(store.tasks.isEmpty)

        let onDisk = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(onDisk, "# Tasks\n")
    }
}
