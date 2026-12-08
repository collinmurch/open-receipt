import Foundation

public nonisolated enum CurrencyCode {
  /// Whether `code` has the shape of an ISO 4217 code: three letters.
  public static func isWellFormed(_ code: String) -> Bool {
    code.count == 3 && code.unicodeScalars.allSatisfy(CharacterSet.letters.contains)
  }
}
