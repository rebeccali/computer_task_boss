import Foundation

/// A single checkbox task parsed from a Markdown file.
public struct TaskItem: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let lineIndex: Int
    public let title: String
    public let isCompleted: Bool
    public let indent: String
    public let bullet: String
    public let section: String?
    public let isPersistent: Bool

    public init(
        id: String? = nil,
        lineIndex: Int,
        title: String,
        isCompleted: Bool,
        indent: String = "",
        bullet: String = "-",
        section: String? = nil,
        isPersistent: Bool = false
    ) {
        self.id = id ?? "line-\(lineIndex)"
        self.lineIndex = lineIndex
        self.title = title
        self.isCompleted = isCompleted
        self.indent = indent
        self.bullet = bullet
        self.section = section
        self.isPersistent = isPersistent
    }
}

/// Lossless parser and editor for GFM checkbox tasks inside an arbitrary Markdown file.
/// Preserves headings, prose, blank lines, indentation, bullet markers, and LF vs CRLF line endings.
public struct MarkdownTaskDocument: Equatable, Sendable {
    public private(set) var lines: [String]
    public private(set) var hadTrailingNewline: Bool
    public private(set) var lineEnding: String

    public init(markdown: String) {
        let usesCRLF = markdown.contains("\r\n")
        self.lineEnding = usesCRLF ? "\r\n" : "\n"
        let normalized = usesCRLF ? markdown.replacingOccurrences(of: "\r\n", with: "\n") : markdown
        self.hadTrailingNewline = normalized.hasSuffix("\n")

        if normalized.isEmpty {
            self.lines = []
        } else {
            var split = normalized.components(separatedBy: "\n")
            if self.hadTrailingNewline, split.last == "" {
                split.removeLast()
            }
            self.lines = split
        }
    }

    /// Parses all GFM checkbox items (`- [ ] ...`, `* [x] ...`, `+ [X] ...`).
    public var tasks: [TaskItem] {
        var result: [TaskItem] = []
        var currentSection: String?

        for (index, line) in lines.enumerated() {
            if let heading = Self.parseHeading(line) {
                currentSection = heading
                continue
            }
            if let parsed = Self.parseTaskLine(line, lineIndex: index, section: currentSection) {
                result.append(parsed)
            }
        }
        return result
    }

    public var incompleteTasks: [TaskItem] {
        tasks.filter { !$0.isCompleted }
    }

    public var completedTasks: [TaskItem] {
        tasks.filter { $0.isCompleted }
    }

    /// Serializes the document back to Markdown, preserving original structure and line endings.
    public func serialize() -> String {
        guard !lines.isEmpty else { return "" }
        let body = lines.joined(separator: lineEnding)
        return hadTrailingNewline ? body + lineEnding : body
    }

    /// Reconciles a potentially stale `(id, fallbackTitle)` reference after external file edits.
    /// 1. Exact `(id, title)` match.
    /// 2. Incomplete task matching `fallbackTitle` (closest lineIndex if duplicates exist).
    /// 3. Any task matching `fallbackTitle`.
    /// 4. Exact `id` match only if `fallbackTitle` is nil.
    public func findTask(id: String, fallbackTitle: String? = nil) -> TaskItem? {
        let all = tasks
        if let fallbackTitle {
            if let exact = all.first(where: { $0.id == id && $0.title == fallbackTitle }) {
                return exact
            }
            let targetLine = Self.extractLineIndex(from: id)
            let incompleteMatches = all.filter { !$0.isCompleted && $0.title == fallbackTitle }
            if let closest = Self.closestTask(in: incompleteMatches, to: targetLine) {
                return closest
            }
            let anyMatches = all.filter { $0.title == fallbackTitle }
            if let closest = Self.closestTask(in: anyMatches, to: targetLine) {
                return closest
            }
            return nil
        }
        return all.first { $0.id == id }
    }

    /// Sets completion state for a task at `lineIndex`. Returns true if modified.
    @discardableResult
    public mutating func setCompleted(_ completed: Bool, at lineIndex: Int) -> Bool {
        guard lines.indices.contains(lineIndex),
              let existing = Self.parseTaskLine(lines[lineIndex], lineIndex: lineIndex, section: nil)
        else {
            return false
        }
        let mark = completed ? "x" : " "
        lines[lineIndex] = "\(existing.indent)\(existing.bullet) [\(mark)] \(existing.title)"
        return true
    }

    /// Toggles completion state for a task at `lineIndex`. Returns the new state, or nil if invalid.
    @discardableResult
    public mutating func toggleCompleted(at lineIndex: Int) -> Bool? {
        guard lines.indices.contains(lineIndex),
              let existing = Self.parseTaskLine(lines[lineIndex], lineIndex: lineIndex, section: nil)
        else {
            return nil
        }
        let nextState = !existing.isCompleted
        setCompleted(nextState, at: lineIndex)
        return nextState
    }

    /// Sanitizes a user-entered task title to prevent newline/control-character Markdown injection.
    public static func sanitizeTitle(_ raw: String) -> String {
        let singleLine = raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        let filtered = singleLine.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let collapsed = String(String.UnicodeScalarView(filtered))
            .components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed
    }

    /// Appends a new unchecked task. Inserts right after the last existing task if present,
    /// otherwise appends to the end of the file. Returns the created `TaskItem`.
    @discardableResult
    public mutating func appendTask(title: String) -> TaskItem? {
        let cleaned = Self.sanitizeTitle(title)
        guard !cleaned.isEmpty else { return nil }

        let newLine = "- [ ] \(cleaned)"
        hadTrailingNewline = true

        if let lastTask = tasks.last {
            let insertIndex = lastTask.lineIndex + 1
            lines.insert(newLine, at: insertIndex)
            return Self.parseTaskLine(newLine, lineIndex: insertIndex, section: lastTask.section)
        } else {
            if lines.isEmpty {
                lines = ["# Tasks", "", newLine]
            } else {
                if let last = lines.last, !last.trimmingCharacters(in: .whitespaces).isEmpty {
                    lines.append("")
                }
                lines.append(newLine)
            }
            let idx = lines.count - 1
            return Self.parseTaskLine(newLine, lineIndex: idx, section: nil)
        }
    }

    /// Removes a task line at `lineIndex`.
    @discardableResult
    public mutating func removeTask(at lineIndex: Int) -> Bool {
        guard lines.indices.contains(lineIndex),
              Self.parseTaskLine(lines[lineIndex], lineIndex: lineIndex, section: nil) != nil
        else {
            return false
        }
        lines.remove(at: lineIndex)
        return true
    }

    /// Removes every checkbox task line (completed or not), keeping headings, prose, and other lines.
    /// Runs of blank lines left behind are collapsed to one, and trailing blank lines are dropped.
    /// Returns the number of tasks removed.
    @discardableResult
    public mutating func removeAllTasks() -> Int {
        var kept: [String] = []
        var removed = 0
        for (index, line) in lines.enumerated() {
            if Self.parseTaskLine(line, lineIndex: index, section: nil) != nil {
                removed += 1
                continue
            }
            let isBlank = line.trimmingCharacters(in: .whitespaces).isEmpty
            if isBlank, let previous = kept.last, previous.trimmingCharacters(in: .whitespaces).isEmpty {
                continue
            }
            kept.append(line)
        }
        guard removed > 0 else { return 0 }
        while let last = kept.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
            kept.removeLast()
        }
        lines = kept
        return removed
    }

    // MARK: - Line Parsing Helpers

    private static func extractLineIndex(from id: String) -> Int? {
        guard id.hasPrefix("line-") else { return nil }
        return Int(id.dropFirst(5))
    }

    private static func closestTask(in candidates: [TaskItem], to targetLine: Int?) -> TaskItem? {
        guard !candidates.isEmpty else { return nil }
        guard let targetLine else { return candidates.first }
        return candidates.min { abs($0.lineIndex - targetLine) < abs($1.lineIndex - targetLine) }
    }

    private static func parseHeading(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("#") else { return nil }
        let withoutHashes = trimmed.drop(while: { $0 == "#" })
        guard withoutHashes.first == " " else { return nil }
        let heading = withoutHashes.trimmingCharacters(in: .whitespaces)
        return heading.isEmpty ? nil : heading
    }

    private static func parseTaskLine(_ line: String, lineIndex: Int, section: String?) -> TaskItem? {
        let indent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
        let rest = line.dropFirst(indent.count)

        guard let firstChar = rest.first,
              firstChar == "-" || firstChar == "*" || firstChar == "+"
        else {
            return nil
        }

        let afterBullet = rest.dropFirst()
        guard afterBullet.first == " " else { return nil }
        let checkboxPart = afterBullet.dropFirst()

        guard checkboxPart.count >= 4 else { return nil }
        let chars = Array(checkboxPart.prefix(4))
        guard chars[0] == "[",
              (chars[1] == " " || chars[1] == "x" || chars[1] == "X"),
              chars[2] == "]",
              chars[3] == " "
        else {
            return nil
        }

        let isCompleted = (chars[1] == "x" || chars[1] == "X")
        let title = String(checkboxPart.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        return TaskItem(
            lineIndex: lineIndex,
            title: title,
            isCompleted: isCompleted,
            indent: indent,
            bullet: String(firstChar),
            section: section
        )
    }

    public static let starterMarkdown: String = """
    # Tasks

    - [ ] Review today's top priorities
    - [ ] Clear inbox and messages
    - [ ] Deep work block
    """
}
