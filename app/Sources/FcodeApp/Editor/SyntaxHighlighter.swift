import Foundation

/// The languages fcode can syntax-highlight, mapped from a file extension.
/// Highlighting itself is done by Highlightr (highlight.js); this enum just
/// resolves the extension to a highlight.js language identifier.
enum CodeLanguage: Equatable {
  case named(String)
  case plain

  init(fileExtension ext: String) {
    switch ext.lowercased() {
    case "swift": self = .named("swift")
    case "ts", "tsx": self = .named("typescript")
    case "js", "jsx", "mjs", "cjs": self = .named("javascript")
    case "py": self = .named("python")
    case "rb": self = .named("ruby")
    case "go": self = .named("go")
    case "rs": self = .named("rust")
    case "java": self = .named("java")
    case "kt": self = .named("kotlin")
    case "c", "h": self = .named("c")
    case "cpp", "cc", "hpp": self = .named("cpp")
    case "cs": self = .named("csharp")
    case "php": self = .named("php")
    case "scala": self = .named("scala")
    case "lua": self = .named("lua")
    case "sql": self = .named("sql")
    case "sh", "zsh", "bash": self = .named("bash")
    case "html", "vue", "svelte": self = .named("xml")
    case "xml": self = .named("xml")
    case "css": self = .named("css")
    case "scss", "sass": self = .named("scss")
    case "less": self = .named("less")
    case "json": self = .named("json")
    case "yaml", "yml": self = .named("yaml")
    case "toml": self = .named("ini")
    case "md", "markdown": self = .named("markdown")
    default: self = .plain
    }
  }

  /// The highlight.js language name, or `nil` for no highlighting.
  var highlightrName: String? {
    switch self {
    case .named(let name): return name
    case .plain: return nil
    }
  }
}
