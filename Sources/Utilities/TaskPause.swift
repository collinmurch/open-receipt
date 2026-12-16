nonisolated extension Task where Success == Never, Failure == Never {
  /// Waits for `duration`, returning `false` if the task is cancelled first, as when the view that
  /// started it goes away: `guard await Task.pause(for: .seconds(1)) else { return }`.
  static func pause(for duration: Duration) async -> Bool {
    do {
      try await sleep(for: duration)
      return true
    } catch {
      return false
    }
  }
}
