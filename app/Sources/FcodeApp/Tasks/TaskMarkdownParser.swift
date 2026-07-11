import Foundation

/// Parses and rewrites GitHub-style markdown checklists into structured,
/// actionable tasks. The parser is line-based and lossless: toggling any task
/// or subtask rewrites exactly the one line it came from, so the rest of the
/// file is preserved byte-for-byte.
///
/// A task is a top-level `- [ ]` line plus an indented block beneath it. Inside
/// the block, labelled sections become structured fields:
///
///     - [ ] Title
///       Goal: one sentence on what to do and why.
///       Files:
///         - path/to/file.ts — optional note
///       Commands:
///         - bun test
///       Steps:
///         - [ ] first concrete step
///         - [ ] second step
///       Done when:
///         - [ ] acceptance criterion
///       Notes: free text.
///
/// Checkbox lines that are *more indented* than their task are subtasks (Steps /
/// Done-when), not new top-level tasks.
enum TaskMarkdownParser {
  /// A checklist line like `- [ ] do the thing` or `  * [x] done`.
  static let checkboxPattern = try! NSRegularExpression(
    pattern: #"^(\s*)[-*+]\s+\[([ xX])\]\s+(.*)$"#
  )

  private static let headingPattern = try! NSRegularExpression(
    pattern: #"^#{1,6}\s+(.*)$"#
  )

  /// A non-checkbox bullet or numbered list item: `- foo`, `* foo`, `1. foo`.
  private static let bulletPattern = try! NSRegularExpression(
    pattern: #"^(\s*)(?:[-*+]|\d+[.)])\s+(.*)$"#
  )

  /// A labelled section line like `Goal: …` or `Done when:`.
  private static let labelPattern = try! NSRegularExpression(
    pattern: #"^(\s*)(Goal|Why|Prerequisites?|Prereqs?|Files?|Commands?|Cmds?|Steps?|Tests?|Done when|Acceptance|Notes?)\s*:\s*(.*)$"#,
    options: [.caseInsensitive]
  )

  private enum Label {
    case goal, why, prerequisites, files, commands, steps, tests, doneWhen, notes

    init?(_ raw: String) {
      switch raw.lowercased() {
      case "goal": self = .goal
      case "why": self = .why
      case "prerequisite", "prerequisites", "prereq", "prereqs": self = .prerequisites
      case "file", "files": self = .files
      case "command", "commands", "cmd", "cmds": self = .commands
      case "step", "steps": self = .steps
      case "test", "tests": self = .tests
      case "done when", "acceptance": self = .doneWhen
      case "note", "notes": self = .notes
      default: return nil
      }
    }
  }

  // MARK: Parse

  static func parse(_ markdown: String, sourceURL: URL) -> TaskList {
    let lines = markdown.components(separatedBy: "\n")
    var tasks: [FocusTask] = []
    var currentSection: String?
    var i = 0

    while i < lines.count {
      let line = lines[i]

      if let heading = match(headingPattern, line), let title = group(heading, 1, in: line) {
        currentSection = title.trimmingCharacters(in: .whitespaces)
        i += 1
        continue
      }

      guard let task = match(checkboxPattern, line),
            let checkRange = Range(task.range(at: 2), in: line),
            let titleText = group(task, 3, in: line) else {
        i += 1
        continue
      }

      let taskIndent = indent(of: line)
      let title = titleText.trimmingCharacters(in: .whitespaces)
      let isDone = line[checkRange] == "x" || line[checkRange] == "X"

      let blockEnd = blockEnd(in: lines, taskLineIndex: i, taskIndent: taskIndent)
      var trimmedEnd = blockEnd
      while trimmedEnd > i + 1, lines[trimmedEnd - 1].trimmingCharacters(in: .whitespaces).isEmpty {
        trimmedEnd -= 1
      }
      let blockRange = (i + 1)..<max(i + 1, trimmedEnd)

      let parsed = parseSections(lines, blockRange: blockRange)

      tasks.append(
        FocusTask(
          lineIndex: i,
          title: title,
          isDone: isDone,
          section: currentSection,
          goal: parsed.goal,
          why: parsed.why,
          prerequisites: parsed.prerequisites,
          tests: parsed.tests,
          files: parsed.files,
          commands: parsed.commands,
          steps: parsed.steps,
          doneWhen: parsed.doneWhen,
          details: details(in: lines, blockRange: blockRange),
          detailLineRange: blockRange
        )
      )

      i = blockEnd
    }

    return TaskList(sourceURL: sourceURL, tasks: tasks)
  }

  /// Finds the exclusive end index of a task's indented block. The block is the
  /// run of following lines that are blank, or more-indented than the task —
  /// including more-indented checkboxes (subtasks). It ends at a heading, an
  /// equal-or-less-indented checkbox (a sibling/parent task), or an
  /// equal-or-less-indented non-blank line.
  private static func blockEnd(in lines: [String], taskLineIndex: Int, taskIndent: Int) -> Int {
    var j = taskLineIndex + 1
    while j < lines.count {
      let line = lines[j]
      if line.trimmingCharacters(in: .whitespaces).isEmpty {
        j += 1
        continue
      }
      if match(headingPattern, line) != nil {
        break
      }
      if match(checkboxPattern, line) != nil {
        if indent(of: line) <= taskIndent { break }
        j += 1
        continue
      }
      if indent(of: line) <= taskIndent { break }
      j += 1
    }
    return j
  }

  private struct Sections {
    var goal: String?
    var why: String?
    var prerequisites: String?
    var tests: String?
    var notes: String?
    var files: [TaskFile] = []
    var commands: [String] = []
    var steps: [TaskItem] = []
    var doneWhen: [TaskItem] = []
  }

  private static func parseSections(_ lines: [String], blockRange: Range<Int>) -> Sections {
    var sections = Sections()
    var current: Label?
    var textBuffers: [Label: [String]] = [:]

    func appendText(_ label: Label, _ value: String) {
      textBuffers[label, default: []].append(value)
    }

    for index in blockRange {
      let line = lines[index]
      let trimmed = line.trimmingCharacters(in: .whitespaces)

      if trimmed.isEmpty {
        continue
      }

      if let labelMatch = match(labelPattern, line),
         let rawLabel = group(labelMatch, 2, in: line),
         let label = Label(rawLabel) {
        current = label
        let inline = (group(labelMatch, 3, in: line) ?? "").trimmingCharacters(in: .whitespaces)
        if !inline.isEmpty {
          consume(inline, line: line, lineIndex: index, into: label, sections: &sections, appendText: appendText)
        }
        continue
      }

      guard let label = current else {
        // Unlabelled lead text isn't structured — it stays in the raw `details`
        // string, and `summary` falls back to its first line.
        continue
      }

      consumeLine(line, lineIndex: index, into: label, sections: &sections, appendText: appendText)
    }

    sections.goal = joinedText(textBuffers[.goal])
    sections.why = joinedText(textBuffers[.why])
    sections.prerequisites = joinedText(textBuffers[.prerequisites])
    sections.tests = joinedText(textBuffers[.tests])
    sections.notes = joinedText(textBuffers[.notes])
    return sections
  }

  /// Routes a full source line into the right structured bucket.
  private static func consumeLine(
    _ line: String,
    lineIndex: Int,
    into label: Label,
    sections: inout Sections,
    appendText: (Label, String) -> Void
  ) {
    switch label {
    case .files:
      if let file = parseFile(line) { sections.files.append(file) }
    case .commands:
      if let command = parseCommand(line) { sections.commands.append(command) }
    case .steps:
      sections.steps.append(makeItem(line, lineIndex: lineIndex))
    case .doneWhen:
      sections.doneWhen.append(makeItem(line, lineIndex: lineIndex))
    case .goal, .why, .prerequisites, .tests, .notes:
      appendText(label, line.trimmingCharacters(in: .whitespaces))
    }
  }

  /// Routes inline-after-colon text (e.g. the `bun test` in `Commands: bun test`).
  private static func consume(
    _ inline: String,
    line: String,
    lineIndex: Int,
    into label: Label,
    sections: inout Sections,
    appendText: (Label, String) -> Void
  ) {
    switch label {
    case .files:
      if let file = parseFile(inline, alreadyStripped: true) { sections.files.append(file) }
    case .commands:
      sections.commands.append(stripCode(inline))
    case .steps, .doneWhen:
      break // steps/done-when items live on their own lines, not inline.
    case .goal, .why, .prerequisites, .tests, .notes:
      appendText(label, inline)
    }
  }

  private static func makeItem(_ line: String, lineIndex: Int) -> TaskItem {
    if let checkbox = match(checkboxPattern, line),
       let checkRange = Range(checkbox.range(at: 2), in: line),
       let raw = group(checkbox, 3, in: line) {
      let done = line[checkRange] == "x" || line[checkRange] == "X"
      let refs = splitStepRefs(raw.trimmingCharacters(in: .whitespaces))
      return TaskItem(
        lineIndex: lineIndex,
        text: refs.text,
        isDone: done,
        isCheckable: true,
        files: refs.files,
        commands: refs.commands
      )
    }
    if let bullet = match(bulletPattern, line), let raw = group(bullet, 2, in: line) {
      let refs = splitStepRefs(raw.trimmingCharacters(in: .whitespaces))
      return TaskItem(
        lineIndex: lineIndex,
        text: refs.text,
        isDone: false,
        isCheckable: false,
        files: refs.files,
        commands: refs.commands
      )
    }
    let refs = splitStepRefs(line.trimmingCharacters(in: .whitespaces))
    return TaskItem(
      lineIndex: lineIndex,
      text: refs.text,
      isDone: false,
      isCheckable: false,
      files: refs.files,
      commands: refs.commands
    )
  }

  /// Splits a step's text into prose plus inline file/command refs introduced
  /// by a trailing `→` (ASCII ` -> ` also accepted). Backtick-wrapped tokens
  /// become commands; the rest become file paths. We split on the *last* arrow
  /// so prose like "map A -> B" earlier in the step doesn't get swallowed, and
  /// if nothing parses out we keep the original text intact (lossless display).
  private static func splitStepRefs(
    _ text: String
  ) -> (text: String, files: [TaskFile], commands: [String]) {
    guard let range = lastArrowRange(in: text) else {
      return (text, [], [])
    }
    let prose = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
    let refsPart = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
    guard !refsPart.isEmpty else { return (text, [], []) }

    var files: [TaskFile] = []
    var commands: [String] = []
    for rawToken in refsPart.components(separatedBy: ",") {
      let token = rawToken.trimmingCharacters(in: .whitespaces)
      guard !token.isEmpty else { continue }
      if token.hasPrefix("`"), token.hasSuffix("`"), token.count >= 2 {
        let command = stripCode(token)
        if !command.isEmpty { commands.append(command) }
      } else if let file = parseFile(token, alreadyStripped: true) {
        files.append(file)
      }
    }

    guard !files.isEmpty || !commands.isEmpty else {
      return (text, [], [])
    }
    return (prose.isEmpty ? text : prose, files, commands)
  }

  /// The range of the last `→` (or ` -> `) separator in `text`, if any.
  private static func lastArrowRange(in text: String) -> Range<String.Index>? {
    if let arrow = text.range(of: "→", options: .backwards) {
      return arrow
    }
    return text.range(of: " -> ", options: .backwards)
  }

  private static func parseFile(_ line: String, alreadyStripped: Bool = false) -> TaskFile? {
    let content: String
    if alreadyStripped {
      content = line.trimmingCharacters(in: .whitespaces)
    } else if let bullet = match(bulletPattern, line), let text = group(bullet, 2, in: line) {
      content = text.trimmingCharacters(in: .whitespaces)
    } else {
      content = line.trimmingCharacters(in: .whitespaces)
    }
    guard !content.isEmpty else { return nil }

    let stripped = stripCode(content)
    // The path is the leading whitespace-delimited token; the rest is a note.
    guard let spaceIndex = stripped.firstIndex(where: { $0 == " " || $0 == "\t" }) else {
      return TaskFile(path: stripped, note: nil)
    }
    let path = String(stripped[..<spaceIndex])
    var note = String(stripped[spaceIndex...]).trimmingCharacters(in: .whitespaces)
    // Drop a leading em/en-dash separator for cleaner display.
    note = note.trimmingCharacters(in: CharacterSet(charactersIn: "—–-").union(.whitespaces))
    return TaskFile(path: path, note: note.isEmpty ? nil : note)
  }

  private static func parseCommand(_ line: String) -> String? {
    let content: String
    if let bullet = match(bulletPattern, line), let text = group(bullet, 2, in: line) {
      content = text.trimmingCharacters(in: .whitespaces)
    } else {
      content = line.trimmingCharacters(in: .whitespaces)
    }
    let command = stripCode(content)
    return command.isEmpty ? nil : command
  }

  /// Strips surrounding backticks from inline code.
  private static func stripCode(_ value: String) -> String {
    var s = value.trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("`"), s.hasSuffix("`"), s.count >= 2 {
      s.removeFirst()
      s.removeLast()
    }
    return s.trimmingCharacters(in: .whitespaces)
  }

  private static func joinedText(_ lines: [String]?) -> String? {
    guard let lines, !lines.isEmpty else { return nil }
    let joined = lines.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    return joined.isEmpty ? nil : joined
  }

  // MARK: Raw detail (fallback / "show everything")

  /// The block of `blockRange` as a single dedented string (line breaks and
  /// nested bullets preserved). Returns `nil` when empty.
  private static func details(in lines: [String], blockRange: Range<Int>) -> String? {
    guard !blockRange.isEmpty else { return nil }
    var raw = blockRange.map { lines[$0] }

    while raw.first?.isEmpty == true { raw.removeFirst() }
    while raw.last?.isEmpty == true { raw.removeLast() }
    guard !raw.isEmpty else { return nil }

    let minIndent = raw
      .filter { !$0.isEmpty }
      .map { line in line.prefix { $0 == " " || $0 == "\t" }.count }
      .min() ?? 0

    let dedented = raw.map { line -> String in
      line.isEmpty ? "" : String(line.dropFirst(min(minIndent, line.count)))
    }
    return dedented.joined(separator: "\n")
  }

  // MARK: Rewrites

  /// Returns `markdown` with the checkbox on `lineIndex` set to `isDone`,
  /// preserving the line's original indentation, bullet, and title text. Works
  /// for both top-level tasks and indented subtasks.
  static func setDone(
    _ isDone: Bool,
    lineIndex: Int,
    in markdown: String
  ) -> String {
    var lines = markdown.components(separatedBy: "\n")
    guard lines.indices.contains(lineIndex) else {
      return markdown
    }

    let line = lines[lineIndex]
    guard let match = match(checkboxPattern, line),
          let indentRange = Range(match.range(at: 1), in: line),
          let titleRange = Range(match.range(at: 3), in: line) else {
      return markdown
    }

    let indent = line[indentRange]
    let title = line[titleRange]
    let box = isDone ? "x" : " "
    lines[lineIndex] = "\(indent)- [\(box)] \(title)"
    return lines.joined(separator: "\n")
  }

  /// Replaces the detail block under the task at `taskLineIndex` with
  /// `blockMarkdown` (already indented), keeping the title line and everything
  /// outside the block untouched. Used by the AI "expand task" feature.
  static func replaceDetailBlock(
    taskLineIndex: Int,
    with blockMarkdown: String,
    in markdown: String
  ) -> String {
    var lines = markdown.components(separatedBy: "\n")
    guard lines.indices.contains(taskLineIndex),
          match(checkboxPattern, lines[taskLineIndex]) != nil else {
      return markdown
    }
    let taskIndent = indent(of: lines[taskLineIndex])
    let end = blockEnd(in: lines, taskLineIndex: taskLineIndex, taskIndent: taskIndent)
    var trimmedEnd = end
    while trimmedEnd > taskLineIndex + 1,
          lines[trimmedEnd - 1].trimmingCharacters(in: .whitespaces).isEmpty {
      trimmedEnd -= 1
    }

    let newBlock = blockMarkdown.isEmpty ? [] : blockMarkdown.components(separatedBy: "\n")
    lines.replaceSubrange((taskLineIndex + 1)..<trimmedEnd, with: newBlock)
    return lines.joined(separator: "\n")
  }

  /// Inserts a new `- [ ]` task (with its already-indented detail `block`)
  /// immediately after the task at `taskLineIndex`, matching that task's
  /// indentation and staying in its section. The sibling of `replaceDetailBlock`
  /// used by the "append a follow-up task" flow — it lands the new task right
  /// after the anchor's block and leaves every existing line untouched.
  static func insertTask(
    afterTaskLineIndex taskLineIndex: Int,
    title: String,
    block: String,
    in markdown: String
  ) -> String {
    var lines = markdown.components(separatedBy: "\n")
    guard lines.indices.contains(taskLineIndex),
          match(checkboxPattern, lines[taskLineIndex]) != nil else {
      return markdown
    }
    let taskIndent = indent(of: lines[taskLineIndex])
    let end = blockEnd(in: lines, taskLineIndex: taskLineIndex, taskIndent: taskIndent)
    // Land the new task right after the anchor's block content, before any
    // trailing blank lines that separate it from the next task/section.
    var insertAt = end
    while insertAt > taskLineIndex + 1,
          lines[insertAt - 1].trimmingCharacters(in: .whitespaces).isEmpty {
      insertAt -= 1
    }

    let indentPrefix = String(lines[taskLineIndex].prefix(taskIndent))
    var newLines: [String] = [""]
    newLines.append("\(indentPrefix)- [ ] \(title)")
    if !block.isEmpty {
      newLines.append(contentsOf: block.components(separatedBy: "\n"))
    }
    lines.insert(contentsOf: newLines, at: insertAt)
    return lines.joined(separator: "\n")
  }

  /// A step to render, with optional inline file/command refs that emit as a
  /// trailing `→ path, `command`` suffix on the step line.
  struct RenderStep: Equatable {
    var text: String
    var files: [String]
    var commands: [String]
    /// Whether the step is already checked off — so re-rendering a task (e.g. an
    /// AI re-expand) preserves the progress the user has made.
    var done: Bool

    init(text: String, files: [String] = [], commands: [String] = [], done: Bool = false) {
      self.text = text
      self.files = files
      self.commands = commands
      self.done = done
    }
  }

  /// Renders a structured plan into an indented markdown block ready to splice
  /// under a task line at `baseIndent` spaces.
  static func renderBlock(
    baseIndent: Int,
    goal: String?,
    why: String? = nil,
    prerequisites: String? = nil,
    files: [String],
    commands: [String],
    steps: [RenderStep],
    doneWhen: [String]
  ) -> String {
    let label = String(repeating: " ", count: baseIndent + 2)
    let item = String(repeating: " ", count: baseIndent + 4)
    var out: [String] = []

    if let goal, !goal.isEmpty {
      out.append("\(label)Goal: \(goal)")
    }
    if let why, !why.isEmpty {
      out.append("\(label)Why: \(why)")
    }
    if let prerequisites, !prerequisites.isEmpty {
      out.append("\(label)Prerequisites: \(prerequisites)")
    }
    if !files.isEmpty {
      out.append("\(label)Files:")
      out.append(contentsOf: files.map { "\(item)- \($0)" })
    }
    if !commands.isEmpty {
      out.append("\(label)Commands:")
      out.append(contentsOf: commands.map { "\(item)- \($0)" })
    }
    if !steps.isEmpty {
      out.append("\(label)Steps:")
      out.append(contentsOf: steps.map {
        "\(item)- [\($0.done ? "x" : " ")] \(renderStepLine($0))"
      })
    }
    if !doneWhen.isEmpty {
      out.append("\(label)Done when:")
      out.append(contentsOf: doneWhen.map { "\(item)- [ ] \($0)" })
    }
    return out.joined(separator: "\n")
  }

  /// Renders a single step line: the prose plus any inline `→ file, `cmd``
  /// refs, matching what `splitStepRefs` parses back in (so it round-trips).
  private static func renderStepLine(_ step: RenderStep) -> String {
    var refs = step.files
    refs.append(contentsOf: step.commands.map { "`\($0)`" })
    guard !refs.isEmpty else { return step.text }
    return "\(step.text) → \(refs.joined(separator: ", "))"
  }

  // MARK: Helpers

  private static func indent(of line: String) -> Int {
    line.prefix { $0 == " " || $0 == "\t" }.count
  }

  private static func match(_ regex: NSRegularExpression, _ line: String) -> NSTextCheckingResult? {
    let range = NSRange(line.startIndex..<line.endIndex, in: line)
    return regex.firstMatch(in: line, range: range)
  }

  private static func group(_ match: NSTextCheckingResult, _ index: Int, in line: String) -> String? {
    guard let range = Range(match.range(at: index), in: line) else { return nil }
    return String(line[range])
  }
}
