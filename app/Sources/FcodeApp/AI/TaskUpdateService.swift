import Foundation

/// The brain of the "living task list" loop. As you work you learn things the
/// plan didn't know; this service absorbs that. It takes ONE task, a
/// natural-language instruction ("split step 3", "the API moved to `client.ts`",
/// "add a follow-up task"), and the contents of the files that task already
/// references, and returns a structured revision: either an edited version of
/// this task (`revise`) or a brand-new follow-up task (`append`).
///
/// Modeled on `TaskExpansionService` (structured JSON, strict schema, the same
/// `Context`/`makeClient` shape) so its output is parseable and lossless-ready.
/// Unlike expansion, it runs on a dedicated *large* model
/// (`LLMSettings.taskUpdateModel`) because rewriting a whole task against real
/// code and the rest of the list is the heaviest reasoning fcode does.
@MainActor
final class TaskUpdateService {
  private let secretStore: SecretStore
  private let userDefaults: UserDefaults

  init(secretStore: SecretStore, userDefaults: UserDefaults = .standard) {
    self.secretStore = secretStore
    self.userDefaults = userDefaults
  }

  /// The contents of a file the task references, embedded so the model can
  /// ground the revision in real code without the user having to select any.
  struct FileContext: Equatable {
    let path: String
    let content: String
  }

  /// Everything the model needs to revise THIS task in THIS repo.
  struct Context {
    let projectName: String
    /// The title of the task being updated.
    let taskTitle: String
    /// The task's current detail block (may be terse / empty).
    let currentBlock: String
    /// The user's instruction, e.g. "split step 3 into two".
    let instruction: String
    /// The contents of the files this task already references — the grounded
    /// context for the change, gathered automatically (no manual selection).
    let taskFiles: [FileContext]
    /// An optional snippet the user explicitly attached from the editor (via the
    /// "Attach selection" button) for extra, focused context. `nil` unless the
    /// user opted in — highlighting is never embedded automatically.
    let attachedSelection: FileContext?
    /// Titles of the other tasks in the list — so an `append` doesn't duplicate
    /// an existing task and a `revise` stays consistent with its neighbors.
    let siblingTitles: [String]
    /// A grounded slice of the project's file index (relative paths).
    let candidateFiles: [String]
  }

  /// Whether the model is editing the current task or proposing a new one.
  enum Mode: String {
    case revise
    case append
  }

  /// A single planned step, carrying the file(s) it touches. Whether a step is
  /// checked off is deliberately NOT part of the model's output — that's a
  /// manual UI gesture (`WorkspaceModel.setSubtask`), and existing progress is
  /// preserved separately when a revise is applied.
  struct RevisionStep: Equatable {
    var text: String
    var files: [String]

    init(text: String, files: [String] = []) {
      self.text = text
      self.files = files
    }
  }

  /// The structured revision the model returns.
  struct Revision: Equatable {
    var mode: Mode
    /// A one-line summary of what changed, shown in review.
    var summary: String
    /// For `append`, the new task's title. Ignored for `revise`.
    var title: String
    var goal: String
    var why: String
    var prerequisites: String
    var files: [String]
    var commands: [String]
    var steps: [RevisionStep]
    var doneWhen: [String]

    static func == (lhs: Revision, rhs: Revision) -> Bool {
      lhs.mode == rhs.mode
        && lhs.summary == rhs.summary
        && lhs.title == rhs.title
        && lhs.goal == rhs.goal
        && lhs.why == rhs.why
        && lhs.prerequisites == rhs.prerequisites
        && lhs.files == rhs.files
        && lhs.commands == rhs.commands
        && lhs.steps == rhs.steps
        && lhs.doneWhen == rhs.doneWhen
    }

    var isEmpty: Bool {
      goal.isEmpty && files.isEmpty && commands.isEmpty
        && steps.isEmpty && doneWhen.isEmpty
    }
  }

  func update(_ context: Context) async throws -> Revision {
    let provider = LLMSettings.selectedProvider(userDefaults: userDefaults)
    let model = LLMSettings.taskUpdateModel(for: provider, userDefaults: userDefaults)
    let client = try LLMSettings.makeClient(
      provider: provider,
      secretStore: secretStore,
      userDefaults: userDefaults
    )

    let request = LLMRequest(
      model: model,
      messages: [
        LLMMessage(role: .system, content: systemPrompt),
        LLMMessage(role: .user, content: userPrompt(context))
      ],
      jsonSchemaName: "task_update",
      jsonSchema: schema,
      maxTokens: 1800,
      temperature: 0.2
    )

    let response = try await client.complete(request: request)
    return try Self.parse(response.json)
  }

  /// Parses a structured-output JSON object into a `Revision`. Exposed so tests
  /// can verify the parsing without a live model call.
  static func parse(_ json: JSONValue) throws -> Revision {
    guard let object = json.objectValue else {
      throw LLMClientError.invalidStructuredOutput
    }

    func string(_ key: String) -> String {
      object[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    let mode = Mode(rawValue: string("mode").lowercased()) ?? .revise
    let revision = Revision(
      mode: mode,
      summary: string("summary"),
      title: string("title"),
      goal: string("goal"),
      why: string("why"),
      prerequisites: string("prerequisites"),
      files: strings(object["files"]),
      commands: strings(object["commands"]),
      steps: revisionSteps(object["steps"]),
      doneWhen: strings(object["done_when"])
    )
    guard !revision.isEmpty else {
      throw LLMClientError.invalidStructuredOutput
    }
    return revision
  }

  private static func strings(_ value: JSONValue?) -> [String] {
    (value?.arrayValue ?? [])
      .compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  /// Parses the `steps` array into `RevisionStep`s. Each step is an object with
  /// `text` and a `files` array; a bare string is tolerated as a fallback.
  private static func revisionSteps(_ value: JSONValue?) -> [RevisionStep] {
    (value?.arrayValue ?? []).compactMap { element in
      if let object = element.objectValue {
        let text = object["text"]?.stringValue?
          .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return nil }
        return RevisionStep(text: text, files: strings(object["files"]))
      }
      if let text = element.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
         !text.isEmpty {
        return RevisionStep(text: text)
      }
      return nil
    }
  }

  private var systemPrompt: String {
    """
    You are fcode's task reviser. The user is working through a markdown \
    checklist and has learned something the plan didn't know. Given ONE task, a \
    natural-language instruction, and the contents of the files that task \
    already references, revise that task so the plan reflects reality — or, when \
    the instruction is clearly about NEW work, propose a separate follow-up task \
    instead.

    Decide `mode`:
    - "revise": edit THIS task. Use for rewording, splitting/merging steps, \
    fixing file paths, or adding detail.
    - "append": create a brand-new follow-up task. Only choose this when the \
    work is clearly distinct from the current task (a new unit of work), not \
    just a change to it. Do not append something that duplicates a sibling task.

    Return these fields:
    - mode: "revise" or "append".
    - summary: one plain sentence describing what you changed, for the human \
    reviewing the diff.
    - title: for "append", the new task's title in fcode's terse label style \
    (e.g. keep any "X-1 —" prefix convention the siblings use). For "revise", \
    echo the existing task title.
    - goal: one sentence on what to accomplish.
    - why: 1–2 sentences of context — why it matters, gotchas.
    - prerequisites: what must be true/done first, or "none".
    - files: exact relative file paths to open or create. Prefer paths from the \
    provided file index; only invent a NEW path when clearly required.
    - commands: exact shell commands to run, or omit.
    - steps: 3–7 concrete, ordered actions. Each step has `text` (one imperative \
    action small enough to check off) and a `files` array naming the file(s) \
    THAT step touches (a subset of files above, may be empty). Do NOT track \
    completion — the user checks steps off themselves in the UI.
    - done_when: 2–5 verifiable acceptance criteria.

    Keep it terse and actionable. Do not use markdown formatting inside any \
    field. Do not wrap paths or commands in backticks.
    """
  }

  private func userPrompt(_ context: Context) -> String {
    var lines: [String] = []
    lines.append("Project: \(context.projectName)")
    lines.append("Task being updated: \(context.taskTitle)")
    lines.append("")
    lines.append("--- Instruction ---")
    lines.append(context.instruction.isEmpty ? "(none)" : context.instruction)
    lines.append("")
    lines.append("--- Current task detail (may be terse or empty) ---")
    lines.append(context.currentBlock.isEmpty ? "(none)" : context.currentBlock)

    if !context.taskFiles.isEmpty {
      lines.append("")
      lines.append("--- Contents of the files this task references (grounding) ---")
      for file in context.taskFiles {
        lines.append("")
        lines.append("File: \(file.path)")
        lines.append(file.content.isEmpty ? "(empty)" : file.content)
      }
    }

    if let selection = context.attachedSelection, !selection.content.isEmpty {
      lines.append("")
      lines.append("--- Code the user highlighted and attached (focus here) ---")
      lines.append("From: \(selection.path)")
      lines.append(selection.content)
    }

    lines.append("")
    lines.append("--- Other tasks in this list (don't duplicate on append) ---")
    if context.siblingTitles.isEmpty {
      lines.append("(none)")
    } else {
      lines.append(contentsOf: context.siblingTitles.map { "- \($0)" })
    }

    lines.append("")
    lines.append("--- Project file index (relative paths, a grounded sample) ---")
    if context.candidateFiles.isEmpty {
      lines.append("(file index unavailable)")
    } else {
      lines.append(contentsOf: context.candidateFiles.map { "- \($0)" })
    }

    lines.append("")
    lines.append("Apply the instruction to this task, grounded in the files above.")
    return lines.joined(separator: "\n")
  }

  /// Strict JSON schema so OpenAI's `json_schema` mode accepts it.
  private var schema: JSONValue {
    func stringArray(_ description: String) -> JSONValue {
      .object([
        "type": .string("array"),
        "description": .string(description),
        "items": .object(["type": .string("string")])
      ])
    }

    return .object([
      "type": .string("object"),
      "properties": .object([
        "mode": .object([
          "type": .string("string"),
          "description": .string("Either \"revise\" (edit this task) or \"append\" (a new follow-up task)."),
          "enum": .array([.string("revise"), .string("append")])
        ]),
        "summary": .object([
          "type": .string("string"),
          "description": .string("One sentence describing what changed, for the reviewer.")
        ]),
        "title": .object([
          "type": .string("string"),
          "description": .string("The task title (new title for append, echoed title for revise).")
        ]),
        "goal": .object([
          "type": .string("string"),
          "description": .string("One sentence: what to accomplish.")
        ]),
        "why": .object([
          "type": .string("string"),
          "description": .string("1–2 sentences of context: why it matters, key gotchas.")
        ]),
        "prerequisites": .object([
          "type": .string("string"),
          "description": .string("What must be done/true first, or \"none\".")
        ]),
        "files": stringArray("Exact relative file paths to open or create."),
        "commands": stringArray("Exact shell commands to run for this task."),
        "steps": .object([
          "type": .string("array"),
          "description": .string("3–7 concrete ordered actions, each checkable."),
          "items": .object([
            "type": .string("object"),
            "properties": .object([
              "text": .object([
                "type": .string("string"),
                "description": .string("One imperative action small enough to check off.")
              ]),
              "files": stringArray("Relative file path(s) this step touches; may be empty.")
            ]),
            "required": .array([.string("text"), .string("files")]),
            "additionalProperties": .bool(false)
          ])
        ]),
        "done_when": stringArray("2–5 verifiable acceptance criteria.")
      ]),
      "required": .array([
        .string("mode"), .string("summary"), .string("title"),
        .string("goal"), .string("why"), .string("prerequisites"),
        .string("files"), .string("commands"),
        .string("steps"), .string("done_when")
      ]),
      "additionalProperties": .bool(false)
    ])
  }
}
