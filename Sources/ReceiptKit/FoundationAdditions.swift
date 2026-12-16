import Foundation

nonisolated extension StringProtocol {
  /// The text without surrounding whitespace and newlines.
  public var trimmed: String {
    trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
