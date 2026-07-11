import Foundation

/// One completed guided-typing session.
struct TypingSession: Codable, Equatable, Identifiable {
  var id: UUID
  var date: Date
  var wpm: Double
  /// 0...1.
  var accuracy: Double
  /// Correct characters typed.
  var characters: Int
  var durationMs: Int

  init(
    id: UUID = UUID(),
    date: Date,
    wpm: Double,
    accuracy: Double,
    characters: Int,
    durationMs: Int
  ) {
    self.id = id
    self.date = date
    self.wpm = wpm
    self.accuracy = accuracy
    self.characters = characters
    self.durationMs = durationMs
  }
}

/// Persists a capped history of typing sessions (JSON in `UserDefaults`) and
/// derives simple aggregates. The store is injectable so it's unit-testable.
final class TypingStatsStore {
  private let userDefaults: UserDefaults
  private let key: String
  private let limit: Int

  init(
    userDefaults: UserDefaults = .standard,
    key: String = "fcode.typing.sessions",
    limit: Int = 100
  ) {
    self.userDefaults = userDefaults
    self.key = key
    self.limit = limit
  }

  /// All stored sessions, most recent first.
  func sessions() -> [TypingSession] {
    guard let data = userDefaults.data(forKey: key),
          let decoded = try? JSONDecoder().decode([TypingSession].self, from: data) else {
      return []
    }
    return decoded
  }

  /// Records a session, keeping the newest `limit` (most recent first).
  func record(_ session: TypingSession) {
    var all = sessions()
    all.insert(session, at: 0)
    if all.count > limit {
      all = Array(all.prefix(limit))
    }
    if let data = try? JSONEncoder().encode(all) {
      userDefaults.set(data, forKey: key)
    }
  }

  func clear() {
    userDefaults.removeObject(forKey: key)
  }

  // MARK: Aggregates

  var bestWPM: Double { sessions().map(\.wpm).max() ?? 0 }

  var averageAccuracy: Double {
    let all = sessions()
    guard !all.isEmpty else { return 0 }
    return all.map(\.accuracy).reduce(0, +) / Double(all.count)
  }

  var totalCharacters: Int { sessions().map(\.characters).reduce(0, +) }

  var totalSessions: Int { sessions().count }
}
