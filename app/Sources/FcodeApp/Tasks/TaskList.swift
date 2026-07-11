import Foundation

/// A single checkable line inside a task's plan — one step, or one acceptance
/// criterion. Backed by a real markdown checkbox line when `isCheckable`, so
/// ticking it rewrites exactly that line (see `TaskMarkdownParser.setDone`).
struct TaskItem: Identifiable, Equatable {
  let id = UUID()
  /// 0-based line index in the source markdown (for in-place toggles).
  let lineIndex: Int
  var text: String
  var isDone: Bool
  /// True when the source line is a `- [ ]` checkbox (so it can be ticked).
  /// Plain bullets / numbered steps from hand-authored lists render read-only.
  var isCheckable: Bool
  /// Files this specific step touches, parsed from an inline `→ path, path`
  /// suffix on the step line (so a step can point you straight at its file).
  var files: [TaskFile]
  /// Commands this step runs, parsed from backtick-wrapped tokens after `→`.
  var commands: [String]

  init(
    lineIndex: Int,
    text: String,
    isDone: Bool,
    isCheckable: Bool,
    files: [TaskFile] = [],
    commands: [String] = []
  ) {
    self.lineIndex = lineIndex
    self.text = text
    self.isDone = isDone
    self.isCheckable = isCheckable
    self.files = files
    self.commands = commands
  }

  static func == (lhs: TaskItem, rhs: TaskItem) -> Bool {
    lhs.lineIndex == rhs.lineIndex
      && lhs.text == rhs.text
      && lhs.isDone == rhs.isDone
      && lhs.isCheckable == rhs.isCheckable
      && lhs.files == rhs.files
      && lhs.commands == rhs.commands
  }
}

/// A file the task touches, parsed from a `Files:` bullet. `path` is the leading
/// path token (clickable → opens in the editor); `note` is any trailing prose
/// such as `(new) — does the thing`.
struct TaskFile: Identifiable, Equatable {
  var path: String
  var note: String?
  var id: String { path + "|" + (note ?? "") }
}

/// A single imported task: one markdown checklist line plus an optional indented
/// block beneath it, parsed into a structured, actionable plan (goal, files,
/// commands, checkable steps, acceptance criteria). The block stays
/// round-trippable to markdown — see `TaskMarkdownParser`.
struct FocusTask: Identifiable, Equatable {
  let id = UUID()
  /// 0-based line index of the `- [ ]` title line in the source markdown.
  let lineIndex: Int
  var title: String
  var isDone: Bool
  /// Heading the task lives under, if any (e.g. "Core fixes"). Cosmetic grouping.
  var section: String?

  // MARK: Structured plan
  var goal: String?
  var why: String?
  var prerequisites: String?
  var tests: String?
  var files: [TaskFile]
  var commands: [String]
  var steps: [TaskItem]
  var doneWhen: [TaskItem]

  /// The full indented block under the title, dedented — kept for the raw
  /// "show everything" view and as a fallback when there is no structure.
  var details: String?
  /// Absolute line range of the detail block in the source (title line excluded).
  /// Used to rewrite the whole block when AI expands the task.
  var detailLineRange: Range<Int>

  init(
    lineIndex: Int,
    title: String,
    isDone: Bool,
    section: String? = nil,
    goal: String? = nil,
    why: String? = nil,
    prerequisites: String? = nil,
    tests: String? = nil,
    files: [TaskFile] = [],
    commands: [String] = [],
    steps: [TaskItem] = [],
    doneWhen: [TaskItem] = [],
    details: String? = nil,
    detailLineRange: Range<Int> = 0..<0
  ) {
    self.lineIndex = lineIndex
    self.title = title
    self.isDone = isDone
    self.section = section
    self.goal = goal
    self.why = why
    self.prerequisites = prerequisites
    self.tests = tests
    self.files = files
    self.commands = commands
    self.steps = steps
    self.doneWhen = doneWhen
    self.details = details
    self.detailLineRange = detailLineRange
  }

  /// Whether the task carries a structured, actionable plan (vs. just a blob).
  var hasStructuredPlan: Bool {
    goal != nil || !files.isEmpty || !commands.isEmpty
      || !steps.isEmpty || !doneWhen.isEmpty
  }

  /// The single most useful one-liner: the goal, else the first detail line.
  var summary: String? {
    if let goal, !goal.isEmpty { return goal }
    return details?
      .split(separator: "\n", omittingEmptySubsequences: true)
      .first
      .map { $0.trimmingCharacters(in: .whitespaces) }
  }

  /// THE next concrete action: the first unchecked step (preferring checkable).
  var nextStep: TaskItem? {
    steps.first { $0.isCheckable && !$0.isDone } ?? steps.first { !$0.isDone }
  }

  /// The files the header should surface as the primary "open this" target:
  /// the next step's own files if it carries any, else the task-level files.
  /// Lets the task drive navigation toward exactly the step you're on.
  var navFiles: [TaskFile] {
    if let stepFiles = nextStep?.files, !stepFiles.isEmpty {
      return stepFiles
    }
    return files
  }

  /// Commands the next step carries, if any (else the task-level commands).
  var navCommands: [String] {
    if let stepCommands = nextStep?.commands, !stepCommands.isEmpty {
      return stepCommands
    }
    return commands
  }

  var completedStepCount: Int { steps.filter(\.isDone).count }
  var completedAcceptanceCount: Int { doneWhen.filter(\.isDone).count }

  /// Acceptance is "ready" when every checkable Done-when item is ticked.
  /// (If there are no checkable criteria, completion isn't gated on them.)
  var acceptanceSatisfied: Bool {
    let checkable = doneWhen.filter(\.isCheckable)
    guard !checkable.isEmpty else { return true }
    return checkable.allSatisfy(\.isDone)
  }

  /// Whether anything beyond the title is worth expanding into the detail view.
  var hasExpandableDetails: Bool {
    if hasStructuredPlan { return true }
    guard let details else { return false }
    return details.contains("\n")
  }

  static func == (lhs: FocusTask, rhs: FocusTask) -> Bool {
    lhs.lineIndex == rhs.lineIndex
      && lhs.title == rhs.title
      && lhs.isDone == rhs.isDone
      && lhs.section == rhs.section
      && lhs.goal == rhs.goal
      && lhs.why == rhs.why
      && lhs.prerequisites == rhs.prerequisites
      && lhs.tests == rhs.tests
      && lhs.files == rhs.files
      && lhs.commands == rhs.commands
      && lhs.steps == rhs.steps
      && lhs.doneWhen == rhs.doneWhen
      && lhs.details == rhs.details
  }
}

/// An imported markdown task list. Always knows which task is "current" (the
/// first unchecked one, unless the user has pinned a different one) so the shell
/// can keep it at the top.
struct TaskList: Equatable {
  /// The markdown file this list was parsed from.
  let sourceURL: URL
  /// Every top-level checklist item, in document order.
  var tasks: [FocusTask]

  var firstUnfinished: FocusTask? {
    tasks.first { !$0.isDone }
  }

  var currentTask: FocusTask? { firstUnfinished }

  var completedCount: Int {
    tasks.filter(\.isDone).count
  }

  var isEmpty: Bool { tasks.isEmpty }

  func task(withLineIndex lineIndex: Int) -> FocusTask? {
    tasks.first { $0.lineIndex == lineIndex }
  }
}
