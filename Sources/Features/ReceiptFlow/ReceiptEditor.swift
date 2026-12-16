import Foundation
import Observation
import SplitKit

/// The receipt on screen while it's reviewed and split. Views read and change `draft`, and read
/// what it comes to here, where each is worked out at most once for each change to it.
@Observable
final class ReceiptEditor {
  var draft: ReceiptDraft {
    didSet { derived = Derived() }
  }
  @ObservationIgnored private var derived = Derived()

  init(_ draft: ReceiptDraft) {
    self.draft = draft
  }

  /// How the receipt's amounts add up.
  var balance: ReceiptBalance {
    derive(\.balance) { $0.balance }
  }

  var splitCalculation: ReceiptSplitCalculation {
    derive(\.splitCalculation) { ReceiptSplitCalculator.calculate($0.splitInput, balance: balance) }
  }

  /// What needs fixing in the current values.
  var issues: [ReceiptIssue] {
    derive(\.issues) { $0.issues }
  }

  /// The issues shown beside one row.
  func issues(at location: ReceiptIssueLocation) -> [ReceiptIssue] {
    issues.filter { $0.location == location }
  }

  /// The values worked out from `draft` so far.
  private struct Derived {
    var balance: ReceiptBalance?
    var splitCalculation: ReceiptSplitCalculation?
    var issues: [ReceiptIssue]?
  }

  /// `value` as `make` works it out from `draft`, the first time it's asked for since `draft`
  /// changed. Reading `draft` first means a view that reads the value observes the change.
  private func derive<Value>(
    _ value: WritableKeyPath<Derived, Value?>, _ make: (ReceiptDraft) -> Value
  ) -> Value {
    let draft = draft
    if let cached = derived[keyPath: value] { return cached }
    let made = make(draft)
    derived[keyPath: value] = made
    return made
  }
}
