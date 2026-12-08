import Foundation

nonisolated extension StringProtocol {
  var trimmed: String {
    trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
