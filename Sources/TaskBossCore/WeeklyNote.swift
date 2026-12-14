import Combine
import Foundation

/// An open checkbox task read from the Obsidian weekly note. Read-only: Task Boss never writes to the vault.
public struct WeeklyNoteTask: Identifiable, Equatable, Hashable, Sendable {
    /// Stable within one read of the note: line index plus the cleaned title.
    public let id: String
    public let lineIndex: Int
    /// Display title with Markdown links, wiki links and the 📅 due date stripped out.
    public let title: String
    /// Nearest heading above the task (e.g. "Job stuff"), or "Goals" for callout goals.
    public let section: String?
    /// Due date from a Tasks-plugin `📅 YYYY-MM-DD` marker, as a local start-of-day.
    public let dueDate: Date?
    /// True for tasks inside a `> [!NOTE]` style callout (the weekly goals block).
    public let isGoal: Bool
    /// 0 for a top-level task, 1+ for nested subtasks.
    public let depth: Int

    public init(lineIndex: Int, title: String, section: String?, dueDate: Date?, isGoal: Bool, depth: Int) {
        self.id = "weekly-\(lineIndex)-\(title)"
        self.lineIndex = lineIndex
        self.title = title
        self.section = section
        self.dueDate = dueDate
        self.isGoal = isGoal
        self.depth = depth
    }

    /// A title that is nothing but a link has little to act on, so it ranks lower as a suggestion.
    public var isBareLink: Bool {
        let lower = title.lowercased()
        return !title.contains(" ") && (lower.hasPrefix("http://") || lower.hasPrefix("https://"))
    }
}

// MARK: - Parsing

public enum WeeklyNoteParser {
    /// Sections whose checkboxes aren't to-dos for the day: dropped tasks, approval checkboxes for
    /// AI-suggested vault changes, and the generated summaries. Matched case-insensitively.
    public static let skippedSections: Set<String> = ["dropped", "claude tasks", "summaries"]

    public static func parse(_ markdown: String, calendar: Calendar = .current) -> [WeeklyNoteTask] {
        let lines = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")

        var tasks: [WeeklyNoteTask] = []
        var section: String?
        var skipUntilLevel: Int? // While set, skip everything until a heading at this level or higher.

        for (index, rawLine) in lines.enumerated() {
            if let parsedHeading = parseHeading(rawLine) {
                let (level, heading) = parsedHeading
                if let skipLevel = skipUntilLevel, level > skipLevel {
                    continue
                }
                skipUntilLevel = skippedSections.contains(heading.lowercased()) ? level : nil
                section = heading
                continue
            }
            if skipUntilLevel != nil { continue }

            guard let checkbox = parseOpenCheckbox(rawLine) else { continue }
            let (inCallout, depth, text) = checkbox
            let (title, due) = cleanTitle(text, calendar: calendar)
            guard !title.isEmpty else { continue }
            // "go ahead (check to approve)" style approval boxes aren't tasks.
            if title.lowercased().contains("check to approve") { continue }

            tasks.append(WeeklyNoteTask(
                lineIndex: index,
                title: title,
                section: inCallout ? "Goals" : section,
                dueDate: due,
                isGoal: inCallout,
                depth: depth
            ))
        }
        return tasks
    }

    /// `## Job stuff` → (2, "Job stuff"). Requires a space after the hashes so `#tag` isn't a heading.
    static func parseHeading(_ line: String) -> (Int, String)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("#") else { return nil }
        let hashes = trimmed.prefix(while: { $0 == "#" })
        let rest = trimmed.dropFirst(hashes.count)
        guard hashes.count <= 6, rest.first == " " else { return nil }
        let heading = rest.trimmingCharacters(in: .whitespaces)
        return heading.isEmpty ? nil : (hashes.count, heading)
    }

    /// Returns (isInCallout, depth, text after `[ ] `) for an unchecked checkbox line, else nil.
    static func parseOpenCheckbox(_ line: String) -> (Bool, Int, String)? {
        var rest = Substring(line)
        var inCallout = false
        // Callout / blockquote prefixes: "> ", ">> ".
        while true {
            let stripped = rest.drop(while: { $0 == " " || $0 == "\t" })
            guard stripped.first == ">" else { break }
            inCallout = true
            rest = stripped.dropFirst()
        }
        if inCallout, rest.first == " " { rest = rest.dropFirst() }

        let indent = rest.prefix(while: { $0 == " " || $0 == "\t" })
        let tabs = indent.filter { $0 == "\t" }.count
        let spaces = indent.filter { $0 == " " }.count
        let depth = tabs + spaces / 2
        rest = rest.dropFirst(indent.count)

        guard let bullet = rest.first, bullet == "-" || bullet == "*" || bullet == "+" else { return nil }
        rest = rest.dropFirst()
        guard rest.hasPrefix(" [ ] ") else { return nil }
        let text = String(rest.dropFirst(5))
        return (inCallout, depth, text)
    }

    /// Strips Markdown and Obsidian syntax so titles read cleanly in Task Boss.
    static func cleanTitle(_ raw: String, calendar: Calendar) -> (String, Date?) {
        // Obsidian comments: drop every %%…%% and anything after an unclosed %% (e.g. trailing
        // "%% id: … %%" metadata), then any stray % left at the end.
        var text = replace(#"%%.*?(%%|$)"#, in: raw) { _ in "" }
        while text.hasSuffix("%") || text.hasSuffix(" ") {
            text = String(text.dropLast())
        }

        // 📅 2026-12-03 (Tasks plugin due date)
        var due: Date?
        if let range = text.range(of: #"📅\s*(\d{4})-(\d{2})-(\d{2})"#, options: .regularExpression) {
            let digits = text[range].filter { $0.isNumber || $0 == "-" }
            let parts = digits.split(separator: "-").compactMap { Int($0) }
            if parts.count == 3 {
                due = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            }
            text.removeSubrange(range)
        }

        // [text](url) → text, but keep the URL when the text is itself a URL.
        text = replace(#"\[([^\]]*)\]\(<?([^)>]*)>?\)"#, in: text) { groups in
            let label = groups[1].trimmingCharacters(in: .whitespaces)
            return label.isEmpty ? groups[2] : label
        }
        // [[Note#Heading|Alias]] → Alias, [[Note]] → Note, ![[image.png]] → "".
        text = replace(#"!\[\[[^\]]*\]\]"#, in: text) { _ in "" }
        text = replace(#"\[\[([^\]|]*)\|([^\]]*)\]\]"#, in: text) { groups in groups[2] }
        text = replace(#"\[\[([^\]]*)\]\]"#, in: text) { groups in
            let target = groups[1]
            let page = target.split(separator: "/").last.map(String.init) ?? target
            return page.replacingOccurrences(of: "#", with: " › ")
        }
        // Bold / italic / code markers.
        text = text.replacingOccurrences(of: "**", with: "")
        text = text.replacingOccurrences(of: "__", with: "")
        text = text.replacingOccurrences(of: "`", with: "")
        // Trailing " · " separators left behind by generated rows (e.g. "task · [[Person]]").
        let collapsed = MarkdownTaskDocument.sanitizeTitle(text)
        var trimmed = collapsed
        while trimmed.hasSuffix("·") || trimmed.hasSuffix("-") {
            trimmed = String(trimmed.dropLast()).trimmingCharacters(in: .whitespaces)
        }
        return (trimmed, due)
    }

    private static func replace(_ pattern: String, in text: String, with transform: ([String]) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            var groups: [String] = []
            for g in 0..<match.numberOfRanges {
                let r = match.range(at: g)
                groups.append(r.location == NSNotFound ? "" : ns.substring(with: r))
            }
            result += transform(groups)
            cursor = match.range.location + match.range.length
        }
        result += ns.substring(from: cursor)
        return result
    }
}

// MARK: - Suggestions

public enum WeeklyTaskSuggester {
    /// Normalized form used to tell whether a weekly task is already in the Task Boss list.
    public static func matchKey(_ title: String) -> String {
        MarkdownTaskDocument.sanitizeTitle(title).lowercased()
    }

    /// Picks up to `count` tasks for the day. Order of preference:
    /// 1. overdue or due today, 2. this week's goals, 3. due in the next 7 days,
    /// 4. everything else, top-level before subtasks and bare links last.
    /// Within the last group, picks rotate across sections so the day isn't all one project.
    public static func suggest(
        from tasks: [WeeklyNoteTask],
        excluding existingTitles: [String],
        count: Int = 5,
        today: Date,
        calendar: Calendar = .current
    ) -> [WeeklyNoteTask] {
        let existing = Set(existingTitles.map(matchKey))
        var seen = Set<String>()
        let candidates = tasks.filter { task in
            let key = matchKey(task.title)
            guard !existing.contains(key), !seen.contains(key) else { return false }
            seen.insert(key)
            return true
        }

        let startOfToday = calendar.startOfDay(for: today)
        let weekAhead = calendar.date(byAdding: .day, value: 7, to: startOfToday) ?? startOfToday

        let dueNow = candidates
            .filter { ($0.dueDate.map { $0 <= startOfToday }) ?? false }
            .sorted { ($0.dueDate!, $0.lineIndex) < ($1.dueDate!, $1.lineIndex) }
        let goals = candidates.filter { $0.isGoal && !dueNow.contains($0) }
        let dueSoon = candidates
            .filter { task in
                guard let due = task.dueDate, !dueNow.contains(task), !task.isGoal else { return false }
                return due > startOfToday && due <= weekAhead
            }
            .sorted { ($0.dueDate!, $0.lineIndex) < ($1.dueDate!, $1.lineIndex) }

        var picked: [WeeklyNoteTask] = []
        for task in dueNow + goals + dueSoon where picked.count < count {
            picked.append(task)
        }

        let pickedIDs = Set(picked.map(\.id))
        let rest = candidates.filter { !pickedIDs.contains($0.id) }
        // Tiers: top-level real tasks, then subtasks, then bare links.
        let tiers: [[WeeklyNoteTask]] = [
            rest.filter { $0.depth == 0 && !$0.isBareLink },
            rest.filter { $0.depth > 0 && !$0.isBareLink },
            rest.filter { $0.isBareLink },
        ]
        for tier in tiers where picked.count < count {
            picked += roundRobinBySection(tier, limit: count - picked.count)
        }
        return picked
    }

    private static func roundRobinBySection(_ tasks: [WeeklyNoteTask], limit: Int) -> [WeeklyNoteTask] {
        var order: [String] = []
        var buckets: [String: [WeeklyNoteTask]] = [:]
        for task in tasks {
            let key = task.section ?? ""
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(task)
        }
        var result: [WeeklyNoteTask] = []
        var round = 0
        while result.count < limit {
            var added = false
            for key in order {
                if let bucket = buckets[key], round < bucket.count {
                    result.append(bucket[round])
                    added = true
                    if result.count == limit { break }
                }
            }
            if !added { break }
            round += 1
        }
        return result
    }
}

// MARK: - Locating the note

/// Resolves the weekly note's path from a template. Tokens:
/// `{year}` (Monday's year), `{quarter}` (1–4, from Monday), `{monday}` (Monday as YYYY-MM-DD).
public struct WeeklyNoteLocator: Sendable {
    public static let defaultTemplate = "~/Documents/Obsidian/Journal/{year}-Q{quarter}/{monday}.md"

    public let template: String
    public let calendar: Calendar

    public init(template: String, calendar: Calendar = .current) {
        self.template = template
        self.calendar = calendar
    }

    /// Monday (start of day) of the week containing `date`.
    public func monday(of date: Date) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day) // 1 = Sunday … 7 = Saturday
        let daysSinceMonday = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -daysSinceMonday, to: day) ?? day
    }

    public func path(forWeekOf date: Date) -> String {
        let mon = monday(of: date)
        let comps = calendar.dateComponents([.year, .month, .day], from: mon)
        let year = comps.year ?? 1970
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        let quarter = (month - 1) / 3 + 1
        let mondayString = String(format: "%04d-%02d-%02d", year, month, day)
        let filled = template
            .replacingOccurrences(of: "{year}", with: String(format: "%04d", year))
            .replacingOccurrences(of: "{quarter}", with: String(quarter))
            .replacingOccurrences(of: "{monday}", with: mondayString)
        return (filled as NSString).expandingTildeInPath
    }

    /// This week's note, or last week's if this week's hasn't been created yet (e.g. early Monday).
    public func existingNoteURL(for date: Date, fileManager: FileManager = .default) -> URL? {
        let thisWeek = path(forWeekOf: date)
        if fileManager.fileExists(atPath: thisWeek) { return URL(fileURLWithPath: thisWeek) }
        if let lastWeekDate = calendar.date(byAdding: .day, value: -7, to: date) {
            let lastWeek = path(forWeekOf: lastWeekDate)
            if fileManager.fileExists(atPath: lastWeek) { return URL(fileURLWithPath: lastWeek) }
        }
        return nil
    }
}

// MARK: - Store

/// Reads the weekly note on demand. Never writes to it.
@MainActor
public final class WeeklyNoteStore: ObservableObject {
    @Published public private(set) var tasks: [WeeklyNoteTask] = []
    @Published public private(set) var noteURL: URL?
    @Published public private(set) var lastError: String?

    public var template: String
    private let calendar: Calendar
    private let maxFileSizeBytes: UInt64 = 5 * 1024 * 1024

    public init(template: String, calendar: Calendar = .current) {
        self.template = template
        self.calendar = calendar
    }

    /// Re-reads the note for the week containing `date` (pass the 4 AM-adjusted day).
    public func load(for date: Date = Date()) {
        let locator = WeeklyNoteLocator(template: template, calendar: calendar)
        guard let url = locator.existingNoteURL(for: date) else {
            tasks = []
            noteURL = nil
            lastError = "No weekly note at \(locator.path(forWeekOf: date))"
            return
        }
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            if let size = attrs[.size] as? UInt64, size > maxFileSizeBytes {
                tasks = []
                noteURL = url
                lastError = "Weekly note is too large to read"
                return
            }
            let text = try String(contentsOf: url, encoding: .utf8)
            tasks = WeeklyNoteParser.parse(text, calendar: calendar)
            noteURL = url
            lastError = nil
        } catch {
            tasks = []
            noteURL = url
            lastError = "Couldn't read weekly note: \(error.localizedDescription)"
        }
    }

    /// Weekly tasks that aren't already in the Task Boss list (open or done).
    public func tasksNotIn(_ existingTitles: [String]) -> [WeeklyNoteTask] {
        let existing = Set(existingTitles.map(WeeklyTaskSuggester.matchKey))
        return tasks.filter { !existing.contains(WeeklyTaskSuggester.matchKey($0.title)) }
    }

    /// For previews and tests.
    public func setTasks(_ tasks: [WeeklyNoteTask], noteURL: URL? = nil) {
        self.tasks = tasks
        self.noteURL = noteURL
        self.lastError = nil
    }
}
