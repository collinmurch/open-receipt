import Foundation
import ReceiptKit
import Synchronization

/// Prints each item to standard error once the model has moved past it, so a live run shows
/// what the model writes while it writes it.
final class LivePreviewPrinter: Sendable {
  private let printed = Mutex(0)

  func print(_ preview: ReceiptParsePreview) async {
    // The last row may still be growing, so it is printed when the next one starts.
    let complete = preview.items.dropLast()
    let lines = printed.withLock { count -> [String] in
      // A new read of the same printer starts over.
      if complete.count < count { count = 0 }
      defer { count = complete.count }
      return complete.indices.dropFirst(count).map { Self.line(complete[$0], number: $0 + 1) }
    }
    for line in lines {
      FileHandle.standardError.write(Data((line + "\n").utf8))
    }
  }

  private static func line(_ item: ReceiptParsePreview.Item, number: Int) -> String {
    let quantity = item.quantity.map { " x\($0.formatted())" } ?? ""
    let total = item.lineTotal.map { "\($0)" } ?? "-"
    return "  \(number). \(item.description)\(quantity)  \(total)"
  }
}
