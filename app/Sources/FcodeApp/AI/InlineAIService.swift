import Foundation

/// Turns a selected comment / pseudo-code block into a concrete snippet — and
/// nothing more. The whole point of fcode's AI is that it does *the little
/// thing*, not the whole file: the model is told to return only the code that
/// replaces the selection, sized to the selection.
@MainActor
final class InlineAIService {
  private let secretStore: SecretStore
  private let userDefaults: UserDefaults

  init(secretStore: SecretStore, userDefaults: UserDefaults = .standard) {
    self.secretStore = secretStore
    self.userDefaults = userDefaults
  }

  /// Context the model needs to produce a snippet that fits where it lands.
  struct Context {
    let fileName: String
    let languageHint: String
    /// Source above the selection (already truncated by the caller).
    let before: String
    /// The comment / pseudo-code the user selected.
    let selection: String
    /// Source below the selection (already truncated by the caller).
    let after: String
    /// The task the user is working on right now (title / goal / current step),
    /// so the fill understands the intent behind the selection. `nil` when no
    /// task is pinned.
    let intent: String?
  }

  /// Returns the code that should replace the selection.
  func generate(_ context: Context) async throws -> String {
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
      jsonSchemaName: "inline_code",
      jsonSchema: schema,
      maxTokens: 2400,
      temperature: 0.1
    )

    let response = try await client.complete(request: request)
    guard let code = response.json.objectValue?["code"]?.stringValue else {
      throw LLMClientError.invalidStructuredOutput
    }
    return code
  }

  private var systemPrompt: String {
    """
    You are fcode's inline assistant. The user selected a comment or some \
    pseudo-code inside a source file and wants you to turn ONLY that selection \
    into working code.

    Rules:
    - Return only the code that should replace the selection. Do not restate \
    the surrounding code, and do not write the whole file.
    - Match the file's language, style, and indentation from the surrounding \
    context.
    - Keep it minimal and focused — implement exactly what the selection asks \
    for, nothing more.
    - Do not wrap the result in markdown code fences.
    - If the selection is an instruction comment, you may keep a short version \
    of it as a comment above the implementation if that aids readability.
    - You may be given the task the user is working on. Use it to understand the \
    intent behind the selection and implement what the task needs at this exact \
    spot — but still return only the code for the selection, not the whole step.
    """
  }

  private func userPrompt(_ context: Context) -> String {
    let intentBlock = context.intent.map {
      """

      --- Task you're working on (implement this at the selection) ---
      \($0)
      """
    } ?? ""

    return """
    File: \(context.fileName)
    Language: \(context.languageHint)
    \(intentBlock)
    --- Code before the selection ---
    \(context.before)

    --- Selection to replace (comment / pseudo-code) ---
    \(context.selection)

    --- Code after the selection ---
    \(context.after)

    Return the code that replaces the selection.
    """
  }

  /// `{ "code": string }`, strict so OpenAI's json_schema mode accepts it.
  private var schema: JSONValue {
    .object([
      "type": .string("object"),
      "properties": .object([
        "code": .object([
          "type": .string("string"),
          "description": .string("The code that replaces the user's selection.")
        ])
      ]),
      "required": .array([.string("code")]),
      "additionalProperties": .bool(false)
    ])
  }
}

extension InlineAIService {
  /// Maps a file extension to a human language hint for the prompt.
  static func languageHint(for fileName: String) -> String {
    let ext = (fileName as NSString).pathExtension.lowercased()
    switch ext {
    case "swift": return "Swift"
    case "ts", "tsx": return "TypeScript"
    case "js", "jsx", "mjs", "cjs": return "JavaScript"
    case "py": return "Python"
    case "rs": return "Rust"
    case "go": return "Go"
    case "java": return "Java"
    case "kt": return "Kotlin"
    case "rb": return "Ruby"
    case "c", "h": return "C"
    case "cpp", "cc", "hpp": return "C++"
    case "cs": return "C#"
    case "sh", "zsh", "bash": return "Shell"
    case "html": return "HTML"
    case "css": return "CSS"
    case "json": return "JSON"
    case "md": return "Markdown"
    default: return ext.isEmpty ? "plain text" : ext
    }
  }
}
