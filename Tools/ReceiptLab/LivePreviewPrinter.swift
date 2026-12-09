import Foundation
import ReceiptKit
import Synchronization

/// Prints each item to standard error once the model has moved past it, so a live run shows
/// what the model writes while it writes it. A row still being written is reported each time its
/// description grows by `growthStep` characters, which shows a model stuck repeating text in one
/// field.
final class LivePreviewPrinter: Sendable {
  private static let growthStep = 200

  private struct State {
    var printed = 0
    var reportedLength = 0
    var growing: ReceiptParsePreview.Item?
  }

  private let state = Mutex(State())

  func print(_ preview: ReceiptParsePreview) {
    // The last row may still be growing, so it is printed when the next one starts, or when the
    // read ends.
    let complete = preview.items.dropLast()
    let growing = preview.items.last
    let lines = state.withLock { state -> [String] in
      var lines = complete.indices.dropFirst(state.printed).map {
        Self.line(complete[$0], number: $0 + 1)
      }
      if complete.count > state.printed { state.reportedLength = 0 }
      state.printed = max(state.printed, complete.count)
      state.growing = growing
      if let growing,
        growing.description.count >= state.reportedLength + Self.growthStep
      {
        state.reportedLength = growing.description.count
        lines.append(
          "  … \(preview.items.count). still writing, \(growing.description.count) characters: "
            + String(growing.description.suffix(80)))
      }
      return lines
    }
    Self.write(lines)
  }

  /// Prints the row the read ended on and starts over for the next read.
  func finish() {
    let lines = state.withLock { state -> [String] in
      defer { state = State() }
      return state.growing.map { [Self.line($0, number: state.printed + 1)] } ?? []
    }
    Self.write(lines)
  }

  private static func write(_ lines: [String]) {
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
