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

    public init(
        id: String? = nil,
        lineIndex: Int,
        title: String,
        isCompleted: Bool,
        indent: String = "",
        bullet: String = "-",
        section: String? = nil
    ) {
        self.id = id ?? "line-\(lineIndex)"
        self.lineIndex = lineIndex
        self.title = title
        self.isCompleted = isCompleted
        self.indent = indent
        self.bullet = bullet
        self.section = section
    }
}

/// Lossless parser and editor for GFM checkbox tasks inside an arbitrary Markdown file.
/// Preserves headings, prose, blank lines, indentation, and bullet markers.
public struct MarkdownTaskDocument: Equatable, Sendable {
    public private(set) var lines: [String]
    public private(set) var hadTrailingNewline: Bool

    public init(markdown: String) {
        self.hadTrailingNewline = markdown.hasSuffix("\n")
        if markdown.isEmpty {
            self.lines = []
        } else {
            var split = markdown.components(separatedBy: "\n")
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

    /// Serializes the document back to Markdown, preserving original structure.
    public func serialize() -> String {
        guard !lines.isEmpty else { return "" }
        let body = lines.joined(separator: "\n")
        return hadTrailingNewline ? body + "\n" : body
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

    /// Appends a new unchecked task. Inserts right after the last existing task if present,
    /// otherwise appends to the end of the file. Returns the created `TaskItem`.
    @discardableResult
    public mutating func appendTask(title: String) -> TaskItem? {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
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

    // MARK: - Line Parsing Helpers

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
