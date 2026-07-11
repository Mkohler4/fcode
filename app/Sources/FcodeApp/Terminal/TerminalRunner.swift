import Foundation

/// A minimal, line-buffered command runner scoped to the project directory.
/// Not a full PTY — it runs one command at a time via `zsh -lc` and streams
/// stdout+stderr back to the UI. That covers the "do the terminal thing"
/// loop (build, test, git) without the weight of a real terminal emulator.
@MainActor
final class TerminalRunner: ObservableObject {
  /// A single command + its captured output.
  struct Entry: Identifiable, Equatable {
    let id = UUID()
    let command: String
    var output: String
    var isFinished: Bool
    var exitCode: Int32?
  }

  @Published private(set) var history: [Entry] = []
  @Published private(set) var isRunning = false

  /// The directory commands run in. Set by the workspace when a project opens.
  var workingDirectory: URL?

  /// Called after a command finishes. The workspace uses this to reindex files,
  /// so anything a command created (e.g. `create-next-app`) shows up right away.
  var onFinish: (() -> Void)?

  private var process: Process?

  func run(_ command: String) {
    let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !isRunning else {
      return
    }

    history.append(Entry(command: trimmed, output: "", isFinished: false, exitCode: nil))
    let entryIndex = history.count - 1

    isRunning = true

    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/bin/zsh")
    task.arguments = ["-lc", trimmed]
    if let workingDirectory {
      task.currentDirectoryURL = workingDirectory
    }

    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = pipe
    self.process = task

    pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
      let data = handle.availableData
      guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else {
        return
      }
      Task { @MainActor in
        self?.append(chunk, at: entryIndex)
      }
    }

    task.terminationHandler = { [weak self] proc in
      let code = proc.terminationStatus
      Task { @MainActor in
        self?.finish(at: entryIndex, exitCode: code)
        pipe.fileHandleForReading.readabilityHandler = nil
      }
    }

    do {
      try task.run()
    } catch {
      append("fcode: failed to launch command — \(error.localizedDescription)\n", at: entryIndex)
      finish(at: entryIndex, exitCode: -1)
    }
  }

  func cancel() {
    process?.terminate()
  }

  func clear() {
    guard !isRunning else {
      return
    }
    history.removeAll()
  }

  private func append(_ chunk: String, at index: Int) {
    guard history.indices.contains(index) else {
      return
    }
    history[index].output += chunk
  }

  private func finish(at index: Int, exitCode: Int32) {
    if history.indices.contains(index) {
      history[index].isFinished = true
      history[index].exitCode = exitCode
    }
    isRunning = false
    process = nil
    onFinish?()
  }
}
