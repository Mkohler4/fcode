import Foundation

/// fcode's slim LLM configuration: which provider is active, which model, and
/// a factory that builds the matching `LLMClient` with the key from the
/// (gunk-shared) Keychain. Trimmed from gunk's `LLMSettings`, which also
/// carries decomposition-specific knobs fcode does not need.
enum LLMSettings {
  static let providerStorageKey = "llm.provider"

  static func selectedProvider(userDefaults: UserDefaults = .standard) -> LLMProvider {
    guard let raw = userDefaults.string(forKey: providerStorageKey),
          let provider = LLMProvider(rawValue: raw) else {
      return .anthropic
    }
    return provider
  }

  static func setSelectedProvider(_ provider: LLMProvider, userDefaults: UserDefaults = .standard) {
    userDefaults.set(provider.rawValue, forKey: providerStorageKey)
  }

  static func model(for provider: LLMProvider, userDefaults: UserDefaults = .standard) -> String {
    let stored = userDefaults.string(forKey: provider.modelStorageKey)?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if let stored, !stored.isEmpty {
      return stored
    }
    return provider.defaultModel
  }

  static func setModel(_ model: String, for provider: LLMProvider, userDefaults: UserDefaults = .standard) {
    userDefaults.set(model, forKey: provider.modelStorageKey)
  }

  /// The model used for the heavier "task update" reasoning — a separate,
  /// larger model than the everyday `model(for:)`. Falls back to the provider's
  /// `largeDefaultModel` when the user hasn't picked one.
  static func taskUpdateModel(for provider: LLMProvider, userDefaults: UserDefaults = .standard) -> String {
    let stored = userDefaults.string(forKey: provider.taskModelStorageKey)?
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if let stored, !stored.isEmpty {
      return stored
    }
    return provider.largeDefaultModel
  }

  static func setTaskUpdateModel(_ model: String, for provider: LLMProvider, userDefaults: UserDefaults = .standard) {
    userDefaults.set(model, forKey: provider.taskModelStorageKey)
  }

  /// Builds the client for the active provider, reading the key from the
  /// Keychain. Ollama needs no key (local).
  static func makeClient(
    provider: LLMProvider,
    secretStore: SecretStore,
    userDefaults: UserDefaults = .standard
  ) throws -> LLMClient {
    switch provider {
    case .openAI:
      return OpenAIClient(apiKey: try requireKey(provider, secretStore))
    case .anthropic:
      return AnthropicClient(apiKey: try requireKey(provider, secretStore))
    case .ollama:
      return OllamaClient(baseURL: OllamaClient.configuredBaseURL(userDefaults: userDefaults))
    }
  }

  static func hasKey(for provider: LLMProvider, secretStore: SecretStore) -> Bool {
    if provider == .ollama {
      return true
    }
    let key = (try? secretStore.secret(for: provider.secretAccount)) ?? nil
    return !(key ?? "").isEmpty
  }

  private static func requireKey(_ provider: LLMProvider, _ secretStore: SecretStore) throws -> String {
    let key = (try? secretStore.secret(for: provider.secretAccount)) ?? nil
    guard let key, !key.isEmpty else {
      throw LLMClientError.missingAPIKey
    }
    return key
  }
}
