import Foundation

/// Turns a terse task into a descriptive, step-by-step, executable plan —
/// grounded in the actual repo. Unlike `InlineAIService` (which fills a tiny
/// code selection), this expands the *task itself*: it reads the title, any
/// existing detail, and the project's file index, and returns a structured plan
/// (goal, files, commands, steps, acceptance criteria) that the workspace
/// writes back into the source markdown so it stays portable.
@MainActor
final class TaskExpansionService {
  private let secretStore: SecretStore
  private let userDefaults: UserDefaults

  init(secretStore: SecretStore, userDefaults: UserDefaults = .standard) {
    self.secretStore = secretStore
    self.userDefaults = userDefaults
  }

  /// Everything the model needs to ground the plan in THIS repo.
  struct Context {
    let projectName: String
    let taskTitle: String
    /// The task's existing detail block (may be empty / terse).
    let existingDetail: String
    /// The relative path of the file currently open in the editor, if any.
    let openFilePath: String?
    /// A grounded slice of the project's file index (relative paths),
    /// pre-ranked toward the task title by the caller.
    let candidateFiles: [String]
  }

  /// A single planned step, optionally naming the file(s) it touches so the
  /// rendered markdown can carry the per-step `→ path` navigation hint.
  struct PlanStep: Equatable {
    var text: String
    var files: [String]

    init(text: String, files: [String] = []) {
      self.text = text
      self.files = files
    }
  }

  /// The structured plan the model returns.
  struct Plan: Equatable {
    var goal: String
    var why: String
    var prerequisites: String
    var files: [String]
    var commands: [String]
    var steps: [PlanStep]
    var doneWhen: [String]

    var isEmpty: Bool {
      goal.isEmpty && files.isEmpty && commands.isEmpty && steps.isEmpty && doneWhen.isEmpty
    }
  }

  func expand(_ context: Context) async throws -> Plan {
    let provider = LLMSettings.selectedProvider(userDefaults: userDefaults)
    let model = LLMSettings.model(for: provider, userDefaults: userDefaults)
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
      jsonSchemaName: "task_plan",
      jsonSchema: schema,
      maxTokens: 1600,
      temperature: 0.2
    )

    let response = try await client.complete(request: request)
    guard let object = response.json.objectValue else {
      throw LLMClientError.invalidStructuredOutput
    }

    let plan = Plan(
      goal: object["goal"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
      why: object["why"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
      prerequisites: object["prerequisites"]?.stringValue?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
      files: strings(object["files"]),
      commands: strings(object["commands"]),
      steps: planSteps(object["steps"]),
      doneWhen: strings(object["done_when"])
    )
    guard !plan.isEmpty else {
      throw LLMClientError.invalidStructuredOutput
    }
    return plan
  }

  private func strings(_ value: JSONValue?) -> [String] {
    (value?.arrayValue ?? [])
      .compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
  }

  /// Parses the `steps` array into `PlanStep`s. Each step is an object with a
  /// `text` and a `files` array; a bare string is tolerated as a fallback.
  private func planSteps(_ value: JSONValue?) -> [PlanStep] {
    (value?.arrayValue ?? []).compactMap { element in
      if let object = element.objectValue {
        let text = object["text"]?.stringValue?
          .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return nil }
        return PlanStep(text: text, files: strings(object["files"]))
      }
      if let text = element.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
         !text.isEmpty {
        return PlanStep(text: text)
      }
      return nil
    }
  }

  private var systemPrompt: String {
    """
    You are fcode's task planner. The user has a terse task in a markdown \
    checklist and needs it turned into a clear, concrete, step-by-step plan they \
    can execute inside ONE repository. Be specific and grounded in the repo you \
    are given — do not invent files, frameworks, or commands that the evidence \
    does not support.

    Return a structured plan with these fields:
    - goal: one plain sentence describing what to accomplish.
    - why: 1–2 sentences of context — why this task matters, what depends on it, \
    and any key decision or gotcha the person should understand before starting. \
    This is the part that maximizes understanding, so make it genuinely useful, \
    not a restatement of the goal.
    - prerequisites: what must be true or done first (other tasks, tools, or \
    config). Use "none" if there are no real prerequisites.
    - files: the exact files to open or create for this task. Use relative \
    paths. Prefer paths that appear in the provided file index; only propose a \
    NEW path when the task clearly requires creating a file, and keep it \
    consistent with the repo's existing layout.
    - commands: exact shell commands to run for this task (build / test / run), \
    suitable to paste into a terminal scoped to the project root. Omit if none.
    - steps: 3–7 concrete, ordered actions. Each step has a `text` (a single \
    imperative action small enough to check off — no sub-bullets, no prose \
    paragraphs) and a `files` array naming the exact file(s) THAT step touches \
    (a subset of the files list above). Leave `files` empty for steps that \
    don't open a specific file. This lets the tool point the user straight at \
    the file for the step they're on.
    - done_when: 2–5 verifiable acceptance criteria that prove the task is done \
    (tests green, behavior observed, docs updated). Each is checkable.

    Keep it terse and actionable. Do not use markdown formatting inside any \
    field. Do not wrap paths or commands in backticks.
    """
  }

  private func userPrompt(_ context: Context) -> String {
    var lines: [String] = []
    lines.append("Project: \(context.projectName)")
    lines.append("Task: \(context.taskTitle)")
    if let open = context.openFilePath {
      lines.append("Currently open file: \(open)")
    }
    lines.append("")
    lines.append("--- Existing task detail (may be terse or empty) ---")
    lines.append(context.existingDetail.isEmpty ? "(none)" : context.existingDetail)
    lines.append("")
    lines.append("--- Project file index (relative paths, a grounded sample) ---")
    if context.candidateFiles.isEmpty {
      lines.append("(file index unavailable)")
    } else {
      lines.append(contentsOf: context.candidateFiles.map { "- \($0)" })
    }
    lines.append("")
    lines.append("Produce the structured plan for this task, grounded in the files above.")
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
        "goal": .object([
          "type": .string("string"),
          "description": .string("One sentence: what to accomplish.")
        ]),
        "why": .object([
          "type": .string("string"),
          "description": .string("1–2 sentences of context: why it matters, what depends on it, key gotchas.")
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
        .string("goal"), .string("why"), .string("prerequisites"),
        .string("files"), .string("commands"),
        .string("steps"), .string("done_when")
      ]),
      "additionalProperties": .bool(false)
    ])
  }
}

extension TaskExpansionService {
  /// Picks a grounded, bounded slice of the file index for a task: files whose
  /// path shares word-tokens with the title rank first, then the rest fills in,
  /// capped so the prompt stays small.
  static func candidateFiles(
    for title: String,
    in index: [QuickOpenFile],
    limit: Int = 120
  ) -> [String] {
    guard !index.isEmpty else { return [] }

    let tokens = Set(
      title
        .lowercased()
        .components(separatedBy: CharacterSet.alphanumerics.inverted)
        .filter { $0.count >= 3 }
    )

    func score(_ path: String) -> Int {
      guard !tokens.isEmpty else { return 0 }
      let lower = path.lowercased()
      return tokens.reduce(0) { $0 + (lower.contains($1) ? 1 : 0) }
    }

    let ranked = index
      .map { ($0.relativePath, score($0.relativePath)) }
      .sorted { lhs, rhs in
        if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
        return lhs.0 < rhs.0
      }
      .prefix(limit)
      .map(\.0)

    return Array(ranked)
  }
}
