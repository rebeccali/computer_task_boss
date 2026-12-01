import Foundation
import XCTest
@testable import TaskBossCore

final class WeeklyNoteTests: XCTestCase {
    private func makeCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        return cal
    }

    private func date(_ cal: Calendar, _ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    // Shaped like the real weekly note: goals callout, sections, nested tasks,
    // Claude approval boxes, a Dropped section and a base-22 block.
    private let sampleNote = """
    # 2026-11-30 Week
    # TODO

    > [!NOTE]
    > Goals this Week:
    > - [ ] Read 3 papers related to my curiosity
    > - [x] Finished goal

    ## Odd Limina
    - [ ] Reach back out to Toph
    ## Job stuff
    How do I stay accountable?
    \t- [ ] talk to B Reinhardt - is my plan reasonable?
    - [ ] Apply to cofounder matching at Climate Founders https://www.climatefounders.com/accelerator
    - [x] Already done task
    - [ ] read [the june paper from zesk](https://journals.sagepub.com/doi/x)
    ## Chores
    - [ ] Return amazon stylus, zipper
    - [ ] https://starshot-founders.web.app/
    ### Claude tasks
    - [ ] Suggest: move [[Policy Exploration 2025]] into a subfolder
    \t- [ ] go ahead (check to approve)
    ## Dropped
    - [ ] Dropped task
    # Summaries
    - 2026-11-28: summary
    ## Week
    - [ ] not a task, inside Summaries
    # Notes
    ## Filed
    %% base-22:start %%
    ### Tasks
    - [ ] Ask for 20 minutes next week 📅 2026-12-03 · [[Dana Whitfield]]
    - [ ] Overdue follow up 📅 2026-11-28 · [[Companies/Example Co|Example Co.]]
    %% base-22:end %%
    """

    func testParsesOpenTasksAndSkipsDroppedAndClaudeSections() {
        let cal = makeCalendar()
        let tasks = WeeklyNoteParser.parse(sampleNote, calendar: cal)
        let titles = tasks.map(\.title)

        XCTAssertEqual(titles, [
            "Read 3 papers related to my curiosity",
            "Reach back out to Toph",
            "talk to B Reinhardt - is my plan reasonable?",
            "Apply to cofounder matching at Climate Founders https://www.climatefounders.com/accelerator",
            "read the june paper from zesk",
            "Return amazon stylus, zipper",
            "https://starshot-founders.web.app/",
            "Ask for 20 minutes next week · Dana Whitfield",
            "Overdue follow up · Example Co.",
        ])

        XCTAssertTrue(tasks[0].isGoal)
        XCTAssertEqual(tasks[0].section, "Goals")
        XCTAssertEqual(tasks[1].section, "Odd Limina")
        XCTAssertEqual(tasks[2].depth, 1)
        XCTAssertEqual(tasks[2].section, "Job stuff")
        XCTAssertTrue(tasks[6].isBareLink)
        XCTAssertFalse(tasks[3].isBareLink)
        XCTAssertEqual(tasks[7].section, "Tasks")
        XCTAssertEqual(tasks[7].dueDate, date(cal, 2026, 12, 3))
        XCTAssertNil(tasks[1].dueDate)
    }

    func testSuggestionsPreferDueThenGoalsThenSpreadAcrossSections() {
        let cal = makeCalendar()
        let tasks = WeeklyNoteParser.parse(sampleNote, calendar: cal)
        let today = date(cal, 2026, 12, 1)

        let picks = WeeklyTaskSuggester.suggest(
            from: tasks,
            excluding: ["reach back out to toph"], // already in the list, case-insensitive
            count: 5,
            today: today,
            calendar: cal
        ).map(\.title)

        XCTAssertEqual(picks, [
            "Overdue follow up · Example Co.",          // overdue
            "Read 3 papers related to my curiosity",    // goal
            "Ask for 20 minutes next week · Dana Whitfield", // due within 7 days
            "Apply to cofounder matching at Climate Founders https://www.climatefounders.com/accelerator", // Job stuff
            "Return amazon stylus, zipper",              // Chores: rotates to the next section
        ])
    }

    func testStripsObsidianCommentsFromTitles() {
        let cal = makeCalendar()
        let note = """
        ## A
        - [ ] Call the plumber %% id: 7f3a %%
        - [ ] Book flights %%added by base-22%% 📅 2026-12-03
        - [ ] Return the stylus %%unclosed comment
        - [ ] Read chapter 4 %
        - [ ] Hit 50% of the goal today
        - [ ] %% only a comment %%
        """
        let tasks = WeeklyNoteParser.parse(note, calendar: cal)
        XCTAssertEqual(tasks.map(\.title), [
            "Call the plumber",
            "Book flights",
            "Return the stylus",
            "Read chapter 4",
            "Hit 50% of the goal today",
        ])
        XCTAssertEqual(tasks[1].dueDate, date(cal, 2026, 12, 3))
    }

    func testSuggestReturnsFewerWhenNoteIsSmall() {
        let cal = makeCalendar()
        let tasks = WeeklyNoteParser.parse("## A\n- [ ] One\n- [ ] One\n- [x] Two\n", calendar: cal)
        let picks = WeeklyTaskSuggester.suggest(from: tasks, excluding: [], count: 5, today: date(cal, 2026, 12, 1), calendar: cal)
        XCTAssertEqual(picks.map(\.title), ["One"])
    }

    func testLocatorBuildsQuarterFolderAndMondayName() {
        let cal = makeCalendar()
        let locator = WeeklyNoteLocator(template: "/vault/Journal/{year}-Q{quarter}/{monday}.md", calendar: cal)

        // Tuesday 2026-12-01 → Monday 2026-11-30, Q4.
        XCTAssertEqual(locator.path(forWeekOf: date(cal, 2026, 12, 1, 9)), "/vault/Journal/2026-Q4/2026-11-30.md")
        // Sunday stays in the week that started the previous Monday.
        XCTAssertEqual(locator.path(forWeekOf: date(cal, 2026, 12, 6, 22)), "/vault/Journal/2026-Q4/2026-11-30.md")
        // Monday itself.
        XCTAssertEqual(locator.path(forWeekOf: date(cal, 2026, 12, 7, 8)), "/vault/Journal/2026-Q4/2026-12-07.md")
        // Quarter comes from Monday: Wed 2026-04-01 belongs to Monday 2026-03-30 (Q1).
        XCTAssertEqual(locator.path(forWeekOf: date(cal, 2026, 4, 1, 9)), "/vault/Journal/2026-Q1/2026-03-30.md")
    }

    func testLocatorFallsBackToLastWeeksNote() throws {
        let cal = makeCalendar()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("weekly-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let locator = WeeklyNoteLocator(template: dir.path + "/{monday}.md", calendar: cal)
        let monday = date(cal, 2026, 12, 7, 8)
        XCTAssertNil(locator.existingNoteURL(for: monday))

        try "- [ ] last week".write(to: dir.appendingPathComponent("2026-11-30.md"), atomically: true, encoding: .utf8)
        XCTAssertEqual(locator.existingNoteURL(for: monday)?.lastPathComponent, "2026-11-30.md")

        try "- [ ] this week".write(to: dir.appendingPathComponent("2026-12-07.md"), atomically: true, encoding: .utf8)
        XCTAssertEqual(locator.existingNoteURL(for: monday)?.lastPathComponent, "2026-12-07.md")
    }

    func testFirstPromptOfDayUsesFourAMBoundary() {
        let cal = makeCalendar()
        let schedule = DailyResetSchedule(hour: 4, calendar: cal)

        XCTAssertTrue(schedule.isFirstPromptOfDay(lastShown: nil, now: date(cal, 2026, 12, 1, 9)))
        // Shown at 9 AM, again at 3 PM: not the first any more.
        XCTAssertFalse(schedule.isFirstPromptOfDay(lastShown: date(cal, 2026, 12, 1, 9), now: date(cal, 2026, 12, 1, 15)))
        // 1 AM the next night still belongs to the same day.
        XCTAssertFalse(schedule.isFirstPromptOfDay(lastShown: date(cal, 2026, 12, 1, 9), now: date(cal, 2026, 12, 2, 1)))
        // After 4 AM it's a new day.
        XCTAssertTrue(schedule.isFirstPromptOfDay(lastShown: date(cal, 2026, 12, 1, 9), now: date(cal, 2026, 12, 2, 7)))

        XCTAssertEqual(schedule.logicalDay(of: date(cal, 2026, 12, 2, 1)), date(cal, 2026, 12, 1))
        XCTAssertEqual(schedule.logicalDay(of: date(cal, 2026, 12, 2, 7)), date(cal, 2026, 12, 2))
    }

    @MainActor
    func testWeeklyNoteSettingsPersist() {
        let suite = "WeeklyNoteTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.weeklyNoteEnabled)
        XCTAssertEqual(settings.weeklyNotePathTemplate, WeeklyNoteLocator.defaultTemplate)
        XCTAssertEqual(settings.morningSuggestionCount, 5)
        XCTAssertNil(settings.lastMorningPromptDate)

        settings.weeklyNoteEnabled = false
        settings.weeklyNotePathTemplate = "~/vault/{monday}.md"
        settings.morningSuggestionCount = 3
        let shown = Date(timeIntervalSince1970: 1_800_000_000)
        settings.lastMorningPromptDate = shown

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertFalse(reloaded.weeklyNoteEnabled)
        XCTAssertEqual(reloaded.weeklyNotePathTemplate, "~/vault/{monday}.md")
        XCTAssertEqual(reloaded.morningSuggestionCount, 3)
        XCTAssertEqual(reloaded.lastMorningPromptDate, shown)
    }
}
