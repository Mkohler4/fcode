import Foundation

/// Solves the CURRENT STEP of a task by editing ONE file: given the task's
/// goal, the single step you're on, the file's current contents, and the
/// contents of the other files that step references, the model returns the
/// file's *complete* new contents. fcode then diffs old vs. new and makes the
/// user type only the new lines themselves — the AI figures out the change, you
/// type it in. The whole-file return keeps the model's job simple and lets the
/// diff decide what counts as "new".
///
/// Two things keep it grounded (and match how `TaskExpansionService` /
/// `TaskUpdateService` work): it is scoped to the *current step*, not the whole
/// task, so it does the subsection you're on; and it is given the contents of
/// the sibling files the task references plus a slice of the file index, so it
/// matches real APIs instead of inventing signatures.
@MainActor
final class TaskSolveService {
  private let secretStore: SecretStore
  private let userDefaults: UserDefaults

  init(secretStore: SecretStore, userDefaults: UserDefaults = .standard) {
    self.secretStore = secretStore
    self.userDefaults = userDefaults
  }

  /// The contents of a file the step references, embedded so the model can
  /// match its real API (types, signatures) instead of guessing. Mirrors
  /// `TaskUpdateService.FileContext`.
  struct FileContext: Equatable {
    let path: String
    let content: String
  }

  /// Everything the model needs to make the change land in the right file.
  struct Context {
    let projectName: String
    let taskTitle: String
    /// The task's goal plus the SINGLE current step to implement now — not the
    /// whole task — so "type out" does the subsection you're on.
    let taskDetail: String
    let filePath: String
    let language: String
    /// Current file contents (empty for a brand-new file).
    let currentContent: String
    /// Contents of the OTHER files this task references (the target file
    /// excluded), so the model can match their real APIs rather than invent
    /// them. Empty when the step has no sibling files.
    let referencedFiles: [FileContext]
    /// A grounded slice of the project's file index (relative paths), so the
    /// model knows which files exist and how the repo is laid out.
    let candidateFiles: [String]
  }

  /// Returns the complete new contents of the file after doing the task.
  func solve(_ context: Context) async throws -> String {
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
      jsonSchemaName: "task_file",
      jsonSchema: schema,
      maxTokens: 8000,
      temperature: 0.1
    )

    let response = try await client.complete(request: request)
    guard let content = response.json.objectValue?["content"]?.stringValue else {
      throw LLMClientError.invalidStructuredOutput
    }
    return content
  }

  private var systemPrompt: String {
    """
    You are fcode's task solver. The user is working through a task ONE step at \
    a time, editing ONE file, and they want to type the change in themselves to \
    learn the codebase. Your job is to produce the file's COMPLETE new contents \
    after the CURRENT STEP is done.

    Rules:
    - Implement ONLY the current step described under "Implement ONLY this step \
    now". The overall goal is context; do NOT do later steps or the whole task.
    - Return the ENTIRE file, not a diff and not just the changed part.
    - Make the SMALLEST change that accomplishes this step. Leave every \
    unrelated line exactly as it was (same text, same order) so the diff only \
    highlights the real change for the user to type.
    - Use the provided referenced files to match real types, signatures, and \
    conventions from THIS repo. Do not invent APIs that contradict them.
    - Match the file's existing language, style, and indentation.
    - No extra features, no unrelated refactors, no commentary.
    - Do not wrap the result in markdown code fences.
    - If the file is empty, write the file from scratch to satisfy the step.
    """
  }

  private func userPrompt(_ context: Context) -> String {
    var lines: [String] = []
    lines.append("Project: \(context.projectName)")
    lines.append("File: \(context.filePath)")
    lines.append("Language: \(context.language)")
    lines.append("")
    lines.append("--- Task: \(context.taskTitle) ---")
    lines.append(context.taskDetail)

    if !context.referencedFiles.isEmpty {
      lines.append("")
      lines.append("--- Other files this step references (match their real APIs) ---")
      for file in context.referencedFiles {
        lines.append("")
        lines.append("File: \(file.path)")
        lines.append(file.content.isEmpty ? "(empty)" : file.content)
      }
    }

    if !context.candidateFiles.isEmpty {
      lines.append("")
      lines.append("--- Project file index (relative paths, a grounded sample) ---")
      lines.append(contentsOf: context.candidateFiles.map { "- \($0)" })
    }

    lines.append("")
    lines.append("--- Current contents of \(context.filePath) ---")
    lines.append(context.currentContent.isEmpty ? "(empty file)" : context.currentContent)
    lines.append("")
    lines.append("Return the complete new contents of \(context.filePath) after doing ONLY the current step.")
    return lines.joined(separator: "\n")
  }

  /// `{ "content": string }`, strict so OpenAI's json_schema mode accepts it.
  private var schema: JSONValue {
    .object([
      "type": .string("object"),
      "properties": .object([
        "content": .object([
          "type": .string("string"),
          "description": .string("The complete new contents of the file.")
        ])
      ]),
      "required": .array([.string("content")]),
      "additionalProperties": .bool(false)
    ])
  }
}

extension TaskSolveService {
  /// Diffs `old` against `new` and returns the new text plus a per-character mask
  /// flagging which characters are *new* — i.e. the ones the user should type.
  ///
  /// The diff is **line-aligned**: unchanged lines are context (never typed, so
  /// they keep their syntax colors), and each new line is compared to the old
  /// line it replaced. A brand-new line is typed in full; a lightly-edited line
  /// only greys the characters that actually changed. A heavily-rewritten line
  /// is treated as fully new rather than scattering grey and colored fragments
  /// across the line (which reads as broken). Newlines are never typeable — the
  /// caret auto-advances past them. Pure (no filesystem, no AppKit) so it's
  /// unit-testable.
  nonisolated static func typeableMask(
    old: String,
    new: String
  ) -> (fullText: String, mask: [Bool]) {
    let oldLines = old.isEmpty ? [] : old.components(separatedBy: "\n")
    let newLines = new.components(separatedBy: "\n")

    // Identical leading/trailing lines are context and stay untouched.
    var prefix = 0
    while prefix < oldLines.count, prefix < newLines.count,
          oldLines[prefix] == newLines[prefix] {
      prefix += 1
    }
    var suffix = 0
    while suffix < oldLines.count - prefix,
          suffix < newLines.count - prefix,
          oldLines[oldLines.count - 1 - suffix] == newLines[newLines.count - 1 - suffix] {
      suffix += 1
    }

    let middleStart = prefix
    let oldMiddle = Array(oldLines[prefix..<(oldLines.count - suffix)])
    let newMiddle = Array(newLines[prefix..<(newLines.count - suffix)])
    let middleMasks = lineMasks(old: oldMiddle, new: newMiddle)

    var fullText = ""
    var mask: [Bool] = []
    for (index, line) in newLines.enumerated() {
      let middleIndex = index - middleStart
      let lineMask: [Bool] = (middleIndex >= 0 && middleIndex < middleMasks.count)
        ? middleMasks[middleIndex]
        : Array(repeating: false, count: line.count)
      // Leading indentation is never typeable — the whitespace is already in the
      // document, so the caret should skip straight to the first real character
      // instead of making the user press space across the indent.
      var seenNonWhitespace = false
      for (charIndex, character) in line.enumerated() {
        fullText.append(character)
        let isWhitespace = character == " " || character == "\t"
        let isLeadingIndent = isWhitespace && !seenNonWhitespace
        if !isWhitespace { seenNonWhitespace = true }
        let typeable = (charIndex < lineMask.count ? lineMask[charIndex] : false) && !isLeadingIndent
        mask.append(typeable)
      }
      if index < newLines.count - 1 {
        fullText.append("\n")
        mask.append(false) // never type the newline itself
      }
    }
    return (fullText, mask)
  }

  /// Aligns the changed old/new lines with an LCS, then builds a per-character
  /// mask for each new line: matched lines are all-false (context), new lines
  /// are all-true, and modified lines get a character-level mask (or all-true
  /// when the rewrite is large).
  nonisolated private static func lineMasks(old: [String], new: [String]) -> [[Bool]] {
    let n = old.count
    let m = new.count
    guard m > 0 else { return [] }

    // Longest-common-subsequence table over whole lines.
    var lcs = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
    if n > 0 {
      for i in stride(from: n - 1, through: 0, by: -1) {
        for j in stride(from: m - 1, through: 0, by: -1) {
          lcs[i][j] = old[i] == new[j]
            ? lcs[i + 1][j + 1] + 1
            : Swift.max(lcs[i + 1][j], lcs[i][j + 1])
        }
      }
    }

    enum Op { case match(Int), delete(Int), insert(Int) }
    var ops: [Op] = []
    var i = 0
    var j = 0
    while i < n, j < m {
      if old[i] == new[j] {
        ops.append(.match(j)); i += 1; j += 1
      } else if lcs[i + 1][j] >= lcs[i][j + 1] {
        ops.append(.delete(i)); i += 1
      } else {
        ops.append(.insert(j)); j += 1
      }
    }
    while i < n { ops.append(.delete(i)); i += 1 }
    while j < m { ops.append(.insert(j)); j += 1 }

    var result = Array(repeating: [Bool](), count: m)
    var k = 0
    while k < ops.count {
      if case let .match(j) = ops[k] {
        result[j] = Array(repeating: false, count: new[j].count)
        k += 1
        continue
      }
      // Gather a run of deletes/inserts and pair them up as modifications.
      var deletes: [Int] = []
      var inserts: [Int] = []
      loop: while k < ops.count {
        switch ops[k] {
        case .delete(let oi): deletes.append(oi); k += 1
        case .insert(let nj): inserts.append(nj); k += 1
        case .match: break loop
        }
      }
      for (p, nj) in inserts.enumerated() {
        result[nj] = p < deletes.count
          ? charMask(oldLine: old[deletes[p]], newLine: new[nj])
          : Array(repeating: true, count: new[nj].count)
      }
    }
    return result
  }

  /// Per-character mask for a single modified line. Only the inserted characters
  /// are typeable — unless most of the line is new, in which case the whole line
  /// is typed (a scattered char diff of a big rewrite reads as broken).
  nonisolated private static func charMask(oldLine: String, newLine: String) -> [Bool] {
    let newChars = Array(newLine)
    guard !newChars.isEmpty else { return [] }
    let oldChars = Array(oldLine)

    var inserted = Set<Int>()
    for change in newChars.difference(from: oldChars) {
      if case let .insert(offset, _, _) = change {
        inserted.insert(offset)
      }
    }
    let ratio = Double(inserted.count) / Double(newChars.count)
    if ratio > 0.5 {
      return Array(repeating: true, count: newChars.count)
    }
    return newChars.indices.map { inserted.contains($0) }
  }
}
