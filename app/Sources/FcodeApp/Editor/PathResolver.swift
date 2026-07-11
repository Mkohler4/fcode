import Foundation

/// Resolves task file references — which may be globs, suffix-only paths, or
/// point at not-yet-created files — against the project's indexed files. The
/// matching logic is pure (index-driven) so it's unit-testable without touching
/// the filesystem; only `fileExists` reads disk.
enum PathResolver {
  /// Whether a path contains glob metacharacters we expand against the index.
  static func isGlob(_ path: String) -> Bool {
    path.contains("*") || path.contains("?")
  }

  /// The outcome of resolving a single task file reference.
  enum Resolution: Equatable {
    /// Exactly one concrete file in the index.
    case single(QuickOpenFile)
    /// Several candidates (a glob, or an ambiguous suffix) — disambiguate in
    /// the picker rather than guessing.
    case multiple([QuickOpenFile])
    /// No match and not a glob — a path that can be scaffolded with
    /// create-and-open. Carries the normalized relative path.
    case missing(String)
  }

  /// Resolves `path` against `index` (the project's known files). Globs expand
  /// to every matching file; a plain path that isn't indexed resolves to
  /// `.missing` so the caller can offer "Create & open".
  static func resolve(_ path: String, in index: [QuickOpenFile]) -> Resolution {
    let normalized = normalize(path)
    guard !normalized.isEmpty else { return .missing(normalized) }

    if isGlob(normalized) {
      let found = matches(pattern: normalized, in: index)
      switch found.count {
      case 0: return .missing(normalized)
      case 1: return .single(found[0])
      default: return .multiple(found)
      }
    }

    if let exact = index.first(where: { $0.relativePath == normalized }) {
      return .single(exact)
    }

    // Accept a unique suffix match (e.g. a ref that omitted a leading dir).
    let suffix = index.filter { $0.relativePath.hasSuffix("/" + normalized) }
    switch suffix.count {
    case 0: return .missing(normalized)
    case 1: return .single(suffix[0])
    default: return .multiple(suffix)
    }
  }

  /// Files in `index` whose relative path matches the glob `pattern`.
  static func matches(pattern: String, in index: [QuickOpenFile]) -> [QuickOpenFile] {
    guard let regex = globRegex(normalize(pattern)) else { return [] }
    return index.filter { file in
      let range = NSRange(file.relativePath.startIndex..., in: file.relativePath)
      return regex.firstMatch(in: file.relativePath, range: range) != nil
    }
  }

  /// Whether a concrete (non-glob) relative path exists under `root`.
  static func fileExists(relativePath: String, root: URL) -> Bool {
    let url = root.appendingPathComponent(normalize(relativePath))
    return FileManager.default.fileExists(atPath: url.path)
  }

  // MARK: Helpers

  private static func normalize(_ path: String) -> String {
    var p = path.trimmingCharacters(in: .whitespaces)
    while p.hasPrefix("./") { p.removeFirst(2) }
    if p.hasPrefix("/") { p.removeFirst() }
    return p
  }

  /// Translates a shell-ish glob into an anchored regex. Supports `?` (one
  /// non-slash char), `*` (any run within a path segment), and `**` (any run
  /// across segments).
  private static func globRegex(_ pattern: String) -> NSRegularExpression? {
    var out = "^"
    let chars = Array(pattern)
    var i = 0
    while i < chars.count {
      let c = chars[i]
      switch c {
      case "*":
        if i + 1 < chars.count, chars[i + 1] == "*" {
          out += ".*"
          i += 2
          if i < chars.count, chars[i] == "/" { i += 1 } // `**/x` also matches `x`
          continue
        }
        out += "[^/]*"
      case "?":
        out += "[^/]"
      case ".", "(", ")", "+", "|", "^", "$", "{", "}", "[", "]", "\\":
        out += "\\" + String(c)
      default:
        out += String(c)
      }
      i += 1
    }
    out += "$"
    return try? NSRegularExpression(pattern: out)
  }
}
