import Foundation

/// Maps a file path (by extension / well-known name) to an SF Symbol, so the
/// picker and task chips show a type-appropriate glyph instead of one generic
/// document icon. Kept tiny and pure so any view can reuse it.
enum FileIcon {
  /// Folder glyph for browse rows.
  static let folder = "folder"

  static func symbol(forPath path: String) -> String {
    let ext = (path as NSString).pathExtension.lowercased()
    let name = (path as NSString).lastPathComponent.lowercased()

    switch ext {
    case "swift":
      return "swift"
    case "ts", "tsx", "js", "jsx", "mjs", "cjs":
      return "curlybraces"
    case "json", "yaml", "yml", "toml":
      return "curlybraces.square"
    case "md", "markdown", "txt", "rtf":
      return "doc.richtext"
    case "html", "xml", "vue", "svelte", "py", "rs", "go", "java", "kt",
         "c", "h", "cpp", "cc", "hpp", "cs", "rb", "php", "lua":
      return "chevron.left.forwardslash.chevron.right"
    case "css", "scss", "sass":
      return "paintbrush"
    case "sh", "zsh", "bash":
      return "terminal"
    case "sql":
      return "cylinder"
    case "png", "jpg", "jpeg", "gif", "svg", "webp":
      return "photo"
    default:
      if name == "makefile" || name == "dockerfile" { return "terminal" }
      return "doc.text"
    }
  }
}
