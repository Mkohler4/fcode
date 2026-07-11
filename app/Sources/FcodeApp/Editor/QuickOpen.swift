import Foundation

/// A file fcode can open. Identified by its relative path so the picker reads
/// like a path list, not a tree.
struct QuickOpenFile: Identifiable, Equatable {
  let url: URL
  let relativePath: String
  var id: String { relativePath }
  var name: String { (relativePath as NSString).lastPathComponent }
}

/// fcode deliberately has no file tree. Quick Open indexes the project's text
/// files once and fuzzy-filters them, so you open exactly the one file you
/// need and nothing else competes for attention.
enum QuickOpen {
  /// Directories never worth showing in a focused editor.
  static let ignoredDirectories: Set<String> = [
    ".git", "node_modules", ".build", "build", "dist", ".next", ".swiftpm",
    "Pods", ".venv", "venv", "__pycache__", ".idea", ".vscode", "DerivedData",
    ".gradle", "target", "out", "coverage"
  ]

  /// File extensions worth opening in the editor (text/code). Extensionless
  /// files are included too (READMEs, Makefiles, dotfiles).
  static let textExtensions: Set<String> = [
    "swift", "ts", "tsx", "js", "jsx", "mjs", "cjs", "py", "rs", "go", "java",
    "kt", "rb", "c", "h", "cpp", "cc", "hpp", "cs", "sh", "zsh", "bash",
    "html", "css", "scss", "json", "yaml", "yml", "toml", "md", "txt", "xml",
    "gradle", "rb", "php", "sql", "env", "lua", "vue", "svelte"
  ]

  /// Walks the project, skipping ignored directories, and returns a flat list
  /// of openable files (capped so huge repos stay responsive).
  static func index(root: URL, limit: Int = 8000) -> [QuickOpenFile] {
    let fm = FileManager.default
    guard let enumerator = fm.enumerator(
      at: root,
      includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
      options: [.skipsHiddenFiles]
    ) else {
      return []
    }

    var results: [QuickOpenFile] = []
    let rootPath = root.standardizedFileURL.path

    for case let fileURL as URL in enumerator {
      if results.count >= limit {
        break
      }

      let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])

      if values?.isDirectory == true {
        if ignoredDirectories.contains(fileURL.lastPathComponent) {
          enumerator.skipDescendants()
        }
        continue
      }

      guard values?.isRegularFile == true else {
        continue
      }

      let ext = fileURL.pathExtension.lowercased()
      let hasNoExtension = ext.isEmpty
      guard textExtensions.contains(ext) || hasNoExtension else {
        continue
      }

      let full = fileURL.standardizedFileURL.path
      let relative = full.hasPrefix(rootPath + "/")
        ? String(full.dropFirst(rootPath.count + 1))
        : fileURL.lastPathComponent
      results.append(QuickOpenFile(url: fileURL, relativePath: relative))
    }

    return results.sorted { $0.relativePath < $1.relativePath }
  }

  /// Fuzzy-filters `files` by `query`, ranking subsequence matches with a bias
  /// toward consecutive characters, word boundaries, and the file name.
  static func filter(_ query: String, in files: [QuickOpenFile], limit: Int = 100) -> [QuickOpenFile] {
    let trimmed = query.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else {
      return Array(files.prefix(limit))
    }

    let needle = trimmed.lowercased()
    let scored: [(QuickOpenFile, Int)] = files.compactMap { file in
      guard let pathScore = fuzzyScore(query: needle, candidate: file.relativePath.lowercased()) else {
        return nil
      }
      // Bonus when the match is in the file name itself.
      let nameBonus = fuzzyScore(query: needle, candidate: file.name.lowercased()) != nil ? 30 : 0
      return (file, pathScore + nameBonus)
    }

    return scored
      .sorted { $0.1 > $1.1 }
      .prefix(limit)
      .map(\.0)
  }

  /// Subsequence fuzzy score, or `nil` if `query` is not a subsequence.
  private static func fuzzyScore(query: String, candidate: String) -> Int? {
    let q = Array(query)
    let c = Array(candidate)
    var qi = 0
    var score = 0
    var lastMatch = -2

    for (ci, char) in c.enumerated() {
      guard qi < q.count else {
        break
      }
      if char == q[qi] {
        score += 1
        if ci == lastMatch + 1 {
          score += 5 // consecutive run
        }
        if ci == 0 || c[ci - 1] == "/" || c[ci - 1] == "_" || c[ci - 1] == "-" || c[ci - 1] == "." {
          score += 8 // word boundary
        }
        lastMatch = ci
        qi += 1
      }
    }

    return qi == q.count ? score : nil
  }
}
