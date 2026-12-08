/// Ends a streaming read once the model has stopped transcribing purchases. Greedy decoding can
/// run past the item section and copy every printed line as a zero-value row, then repeat one of
/// them until the context runs out, so a read is cut short when its rows stop looking like
/// charges.
nonisolated enum ReceiptStreamGuard {
  /// More rows than any real receipt prints.
  static let maximumItemCount = 200
  /// The instructions forbid zero-value rows, so this many in a row means the model has left the
  /// item section.
  static let zeroRunLimit = 8

  /// How many of the finished rows to keep when the read has run away, or `nil` while it still
  /// looks like a receipt. `lineTotals` are the rows written so far, the last of which may still
  /// be growing.
  static func cutoff(lineTotals: [Money?]) -> Int? {
    let finished = lineTotals.dropLast()
    if finished.count >= maximumItemCount { return finished.count }
    let zeroRun = finished.reversed().prefix { ($0 ?? .zero) == .zero }.count
    return zeroRun >= zeroRunLimit ? finished.count - zeroRun : nil
  }

  /// How many leading rows make up the printed subtotal, counting `savings` either way, or `nil`
  /// when no prefix does. A runaway read copies the summary and footer as rows after the items,
  /// so the rows past this point are not purchases.
  static func reconciledCount(lineTotals: [Money], subtotal: Money, savings: Money) -> Int? {
    guard subtotal > .zero else { return nil }
    let targets = [subtotal, subtotal + savings.magnitude]
    var sum = Money.zero
    for (index, lineTotal) in lineTotals.enumerated() {
      sum += lineTotal
      if targets.contains(where: { ($0 - sum).magnitude <= 0.01 }) { return index + 1 }
    }
    return nil
  }
}
