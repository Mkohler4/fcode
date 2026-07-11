import AppKit
import Foundation

/// The currently focused project: a single folder fcode is zoomed into.
struct ProjectInfo: Equatable {
  let url: URL
  var name: String { url.lastPathComponent }
}

/// Opens a project folder, persists it as a security-scoped bookmark, and
/// restores it on next launch. fcode is intentionally single-project.
final class ProjectStore {
  private let bookmarkKey = "fcode.project.bookmark"
  private let userDefaults: UserDefaults

  init(userDefaults: UserDefaults = .standard) {
    self.userDefaults = userDefaults
  }

  /// The folder fcode suggests on first run (the user's `gunk` project).
  static var defaultProjectURL: URL? {
    let candidate = URL(fileURLWithPath: NSHomeDirectory())
      .appendingPathComponent("Documents/new-idea/gunk", isDirectory: true)
    return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
  }

  /// Resolves the last opened project from its bookmark, if any. Tries a
  /// security-scoped resolve first, then a plain one (non-sandboxed builds
  /// can't mint security-scoped bookmarks).
  func restore() -> ProjectInfo? {
    guard let data = userDefaults.data(forKey: bookmarkKey) else {
      return nil
    }

    var isStale = false
    let url = (try? URL(
      resolvingBookmarkData: data,
      options: [.withSecurityScope],
      relativeTo: nil,
      bookmarkDataIsStale: &isStale
    )) ?? (try? URL(
      resolvingBookmarkData: data,
      options: [],
      relativeTo: nil,
      bookmarkDataIsStale: &isStale
    ))

    guard let url, FileManager.default.fileExists(atPath: url.path) else {
      return nil
    }

    _ = url.startAccessingSecurityScopedResource()

    if isStale {
      save(url: url)
    }

    return ProjectInfo(url: url)
  }

  /// Persists a chosen folder as a bookmark — security-scoped when the build
  /// supports it, otherwise a plain bookmark so restore still works.
  func save(url: URL) {
    let data = (try? url.bookmarkData(
      options: [.withSecurityScope],
      includingResourceValuesForKeys: nil,
      relativeTo: nil
    )) ?? (try? url.bookmarkData(
      options: [],
      includingResourceValuesForKeys: nil,
      relativeTo: nil
    ))
    guard let data else {
      return
    }
    userDefaults.set(data, forKey: bookmarkKey)
  }

  /// Presents an open panel to pick a project folder.
  @MainActor
  func chooseFolder(startingAt suggestion: URL? = nil) -> ProjectInfo? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Open project"
    panel.message = "Choose the project folder to focus on."
    if let suggestion {
      panel.directoryURL = suggestion
    }

    guard panel.runModal() == .OK, let url = panel.url else {
      return nil
    }

    _ = url.startAccessingSecurityScopedResource()
    save(url: url)
    return ProjectInfo(url: url)
  }
}
