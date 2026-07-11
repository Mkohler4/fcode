import Foundation
import Security

protocol SecretStore {
  func secret(for account: String) throws -> String?
  func setSecret(_ secret: String?, for account: String) throws
}

enum SecretStoreError: Error, Equatable {
  case unexpectedStatus(OSStatus)
  case invalidData
}

final class KeychainStore: SecretStore {
  private let service: String

  /// Defaults to gunk's Keychain service so an API key configured in gunk is
  /// transparently reused by fcode (the accounts in `LLMProvider` match too).
  init(service: String = "app.gunk.llm") {
    self.service = service
  }

  func secret(for account: String) throws -> String? {
    var query = baseQuery(account: account)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne

    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)

    if status == errSecItemNotFound {
      return nil
    }

    guard status == errSecSuccess else {
      throw SecretStoreError.unexpectedStatus(status)
    }

    guard let data = result as? Data,
          let secret = String(data: data, encoding: .utf8) else {
      throw SecretStoreError.invalidData
    }

    return secret
  }

  func setSecret(_ secret: String?, for account: String) throws {
    guard let secret, !secret.isEmpty else {
      let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
      if status != errSecSuccess && status != errSecItemNotFound {
        throw SecretStoreError.unexpectedStatus(status)
      }
      return
    }

    let data = Data(secret.utf8)
    var query = baseQuery(account: account)
    let attributes = [kSecValueData as String: data]

    let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if updateStatus == errSecSuccess {
      return
    }

    guard updateStatus == errSecItemNotFound else {
      throw SecretStoreError.unexpectedStatus(updateStatus)
    }

    query[kSecValueData as String] = data
    let addStatus = SecItemAdd(query as CFDictionary, nil)

    guard addStatus == errSecSuccess else {
      throw SecretStoreError.unexpectedStatus(addStatus)
    }
  }

  private func baseQuery(account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account
    ]
  }
}

/// Stores secrets in a plain JSON file instead of the Keychain, so fcode never
/// triggers a Keychain-access prompt. By default the file lives at the repo
/// root (`.fcode-secrets.json`), derived from this source file's location, with
/// an Application Support fallback when the repo isn't writable.
///
/// This is a deliberate convenience for a local, single-user tool — the file is
/// plaintext, gitignored, and readable by anything running as you.
final class FileSecretStore: SecretStore {
  private let fileURL: URL

  init(fileURL: URL = FileSecretStore.defaultURL()) {
    self.fileURL = fileURL
  }

  func secret(for account: String) throws -> String? {
    let secrets = load()
    let value = secrets[account]
    return (value?.isEmpty == true) ? nil : value
  }

  func setSecret(_ secret: String?, for account: String) throws {
    var secrets = load()
    if let secret, !secret.isEmpty {
      secrets[account] = secret
    } else {
      secrets.removeValue(forKey: account)
    }
    let data = try JSONEncoder().encode(secrets)
    try FileManager.default.createDirectory(
      at: fileURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try data.write(to: fileURL, options: [.atomic])
    // Owner read/write only.
    try? FileManager.default.setAttributes(
      [.posixPermissions: 0o600],
      ofItemAtPath: fileURL.path
    )
  }

  private func load() -> [String: String] {
    guard let data = try? Data(contentsOf: fileURL),
          let decoded = try? JSONDecoder().decode([String: String].self, from: data) else {
      return [:]
    }
    return decoded
  }

  /// The repo-root `.fcode-secrets.json`, derived from this file's compile-time
  /// path; falls back to `~/Library/Application Support/fcode/secrets.json`.
  static func defaultURL() -> URL {
    if let repoRoot = repoRoot() {
      return repoRoot.appendingPathComponent(".fcode-secrets.json")
    }
    let support = FileManager.default
      .urls(for: .applicationSupportDirectory, in: .userDomainMask)
      .first ?? URL(fileURLWithPath: NSTemporaryDirectory())
    return support
      .appendingPathComponent("fcode", isDirectory: true)
      .appendingPathComponent("secrets.json")
  }

  /// Walks up from this source file (.../fcode/app/Sources/FcodeApp/LLM/) to the
  /// repo root, returning it only if the directory exists and is writable.
  private static func repoRoot(file: String = #filePath) -> URL? {
    var url = URL(fileURLWithPath: file)
    for _ in 0..<5 { url.deleteLastPathComponent() }
    let fm = FileManager.default
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue,
          fm.isWritableFile(atPath: url.path) else {
      return nil
    }
    return url
  }
}

final class InMemorySecretStore: SecretStore {
  private var secrets: [String: String] = [:]

  func secret(for account: String) throws -> String? {
    secrets[account]
  }

  func setSecret(_ secret: String?, for account: String) throws {
    if let secret, !secret.isEmpty {
      secrets[account] = secret
    } else {
      secrets.removeValue(forKey: account)
    }
  }
}
