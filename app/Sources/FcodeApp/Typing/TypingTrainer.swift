import Foundation

/// A pure, UI-free typing engine. Given a target string and what the user has
/// typed so far, it reports per-character status, progress, and live WPM /
/// accuracy. Lenient by design: mismatches are surfaced but never block — the
/// caller decides when to finish. `now` is injectable so the math is testable.
struct TypingTrainer: Equatable {
  /// The text the user is learning by typing.
  let target: String
  /// What the user has typed so far (may diverge from the target — lenient).
  private(set) var typed: String = ""
  /// When the first keystroke landed (nil until typing starts).
  private(set) var startedAt: Date?
  /// When the session was finished (nil until finished).
  private(set) var finishedAt: Date?

  init(target: String) {
    self.target = target
  }

  /// Per-character status for rendering the target.
  enum CharStatus: Equatable { case correct, incorrect, untyped }

  /// Updates the typed text, stamping the start time on the first keystroke.
  mutating func update(typed newValue: String, now: Date = Date()) {
    if startedAt == nil, !newValue.isEmpty {
      startedAt = now
    }
    typed = newValue
  }

  /// Stamps the finish time (keeps the first stamp if already finished).
  mutating func finish(now: Date = Date()) {
    if finishedAt == nil { finishedAt = now }
  }

  /// Status of each target character, aligned to the target's length.
  var statuses: [CharStatus] {
    let targetChars = Array(target)
    let typedChars = Array(typed)
    return targetChars.enumerated().map { index, ch in
      guard index < typedChars.count else { return .untyped }
      return typedChars[index] == ch ? .correct : .incorrect
    }
  }

  /// Typed characters that match the target at their position.
  var correctCount: Int {
    let targetChars = Array(target)
    let typedChars = Array(typed)
    let n = min(targetChars.count, typedChars.count)
    var correct = 0
    for i in 0..<n where targetChars[i] == typedChars[i] { correct += 1 }
    return correct
  }

  /// Characters typed, capped at the target length (ignores over-typing).
  var typedCount: Int { min(typed.count, target.count) }

  /// 0...1 fraction of the target reached.
  var progress: Double {
    guard !target.isEmpty else { return 1 }
    return min(1, Double(typed.count) / Double(target.count))
  }

  /// True once the user has typed at least the whole target's length.
  var reachedEnd: Bool {
    !target.isEmpty && typed.count >= target.count
  }

  /// Elapsed seconds from the first keystroke to `finishedAt` (or `now`).
  func elapsed(now: Date = Date()) -> TimeInterval {
    guard let startedAt else { return 0 }
    let end = finishedAt ?? now
    return max(0, end.timeIntervalSince(startedAt))
  }

  /// Words per minute, standard 5-chars-per-word over correct characters.
  func wpm(now: Date = Date()) -> Double {
    let minutes = elapsed(now: now) / 60
    guard minutes > 0 else { return 0 }
    return (Double(correctCount) / 5) / minutes
  }

  /// Accuracy 0...1: correct characters over characters typed (lenient).
  var accuracy: Double {
    guard typedCount > 0 else { return 1 }
    return Double(correctCount) / Double(typedCount)
  }
}
