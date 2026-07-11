import Foundation

/// Turns a raw shell command into a one-line, plain-English explanation of what
/// it does — so a task doesn't just say "run `npm init -y`" but tells you why.
/// Pure and heuristic: it recognizes the common Node/git/deploy commands these
/// task lists use and returns `nil` for anything it doesn't know (the caller
/// falls back to the step text, which carries the intent).
enum CommandExplainer {
  static func explain(_ raw: String) -> String? {
    let command = raw.trimmingCharacters(in: .whitespaces)
    guard !command.isEmpty else { return nil }
    let lower = command.lowercased()

    // npm / npx ---------------------------------------------------------------
    if lower.hasPrefix("npm init") {
      return "Create package.json (the project manifest)"
    }
    if lower.hasPrefix("npm pkg set") {
      return "Set fields (like scripts) in package.json"
    }
    if lower.hasPrefix("npm install") || lower.hasPrefix("npm i ") || lower == "npm i" {
      let pkgs = packages(after: ["npm", "install"], or: ["npm", "i"], in: command)
      let global = lower.contains(" -g") || lower.contains(" --global")
      let dev = lower.contains(" -d ") || lower.contains(" -D ")
        || lower.contains("--save-dev") || lower.hasSuffix(" -d") || lower.hasSuffix(" -D")
      if pkgs.isEmpty {
        return "Install all dependencies listed in package.json"
      }
      let list = pkgs.joined(separator: ", ")
      if global { return "Install \(list) globally (available as a CLI)" }
      if dev { return "Install \(list) as dev dependencies" }
      return "Install \(list) and add it to package.json"
    }
    if lower.hasPrefix("npm run ") {
      let script = command.dropFirst("npm run ".count)
        .trimmingCharacters(in: .whitespaces)
      switch script {
      case "dev": return "Start the local dev server (hot reload)"
      case "build": return "Build the production bundle"
      case "start": return "Serve the production build"
      case "lint": return "Run the linter over the code"
      default: return "Run the \"\(script)\" script from package.json"
      }
    }
    if lower.hasPrefix("npx ") {
      let tool = command.dropFirst(4).split(separator: " ").first.map(String.init) ?? "a tool"
      return "Run \(tool) once without installing it"
    }

    // git ---------------------------------------------------------------------
    if lower == "git init" { return "Start version control in this folder" }
    if lower.hasPrefix("git add") { return "Stage your changes for the next commit" }
    if lower.hasPrefix("git commit") { return "Save a snapshot of the staged changes" }
    if lower.hasPrefix("git branch -m") { return "Rename the current branch" }
    if lower.hasPrefix("git remote add") { return "Link this repo to a GitHub remote" }
    if lower.hasPrefix("git push") { return "Upload your commits to GitHub" }
    if lower.hasPrefix("git pull") { return "Fetch and merge the remote's commits" }

    // misc --------------------------------------------------------------------
    if lower.hasPrefix("cp ") { return "Copy a file (e.g. the env template)" }
    if lower.hasPrefix("mv ") { return "Move or rename a file" }
    if lower.hasPrefix("mkdir") { return "Create a directory" }
    if lower.hasPrefix("cd ") { return "Change into another directory" }
    if lower.hasPrefix("vercel --prod") { return "Deploy to production on Vercel" }
    if lower.hasPrefix("vercel") { return "Deploy a preview on Vercel" }

    return nil
  }

  /// Package names in an install command: tokens after the verb that aren't flags.
  private static func packages(
    after verb: [String],
    or altVerb: [String],
    in command: String
  ) -> [String] {
    let tokens = command.split(separator: " ").map(String.init)
    let drop: Int
    if tokens.count >= verb.count, Array(tokens.prefix(verb.count)) == verb {
      drop = verb.count
    } else if tokens.count >= altVerb.count, Array(tokens.prefix(altVerb.count)) == altVerb {
      drop = altVerb.count
    } else {
      drop = 1
    }
    return tokens.dropFirst(drop).filter { !$0.hasPrefix("-") }
  }
}
