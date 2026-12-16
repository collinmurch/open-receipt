import Foundation
import ReceiptKit

/// Explains one step of a receipt that doesn't add up: what the receipt prints, what its parts
/// come to, the likely cause, and how to fix it.
public struct ReceiptBalanceNotice: Equatable {
  public enum Kind: Hashable {
    /// The items don't come to the printed subtotal.
    case items
    /// The items and the total agree, but the printed subtotal doesn't.
    case subtotal
    /// The subtotal and adjustments don't come to the printed total.
    case total
  }

  public enum Action: Hashable {
    case addItem(Money)
    case setSubtotal(Money)
    case setTotal(Money)
  }

  public let kind: Kind
  public let title: String
  public let message: String
  public let actions: [Action]

  /// The amount field the notice is about.
  public var field: ReceiptAmountField {
    kind == .total ? .total : .subtotal
  }

  /// The first step of `draft` that doesn't add up, from the items down to the total. Fixing it
  /// reveals the next one, so the subtotal is explained before the total. `balance` is the
  /// draft's, when it's already been worked out.
  public static func notice(
    for draft: ReceiptDraft, balance: ReceiptBalance? = nil
  ) -> ReceiptBalanceNotice? {
    let balance = balance ?? draft.balance
    let currency = draft.displayCurrency
    func formatted(_ amount: Money) -> String {
      amount.formatted(.currency(code: currency))
    }
    let subtotalUnits = balance.subtotalDifferenceUnits
    let totalUnits = balance.totalDifferenceUnits

    if subtotalUnits != 0, let printed = balance.printedSubtotal,
      let calculated = balance.calculatedSubtotal
    {
      if subtotalUnits == -totalUnits {
        return ReceiptBalanceNotice(
          kind: .subtotal,
          title: "Subtotal doesn’t match",
          message: "The items and the total agree, but the subtotal reads "
            + "\(formatted(printed)). It may have been misread.",
          actions: [.setSubtotal(calculated)])
      }
      let difference = balance.subtotalDifference.magnitude
      let isShort = subtotalUnits > 0
      return ReceiptBalanceNotice(
        kind: .items,
        title: isShort
          ? "Items are \(formatted(difference)) short"
          : "Items are \(formatted(difference)) over",
        message: "\(itemsPhrase(for: balance.placement)) come to \(formatted(calculated)), "
          + "but the receipt’s subtotal is \(formatted(printed)). "
          + (isShort
            ? "An item may be missing or misread." : "An item may be extra or misread."),
        actions: isShort
          ? [.addItem(difference), .setSubtotal(calculated)] : [.setSubtotal(calculated)])
    }
    guard totalUnits != 0 else { return nil }
    let difference = balance.totalDifference.magnitude
    let isHigher = totalUnits > 0
    return ReceiptBalanceNotice(
      kind: .total,
      title: isHigher
        ? "Total is \(formatted(difference)) higher"
        : "Total is \(formatted(difference)) lower",
      message: "\(partsPhrase(of: draft, balance: balance)) come to "
        + "\(formatted(balance.calculatedTotal)), "
        + "but the receipt’s total is \(formatted(draft.total)). "
        + (isHigher
          ? "A fee or charge may be missing."
          : "A discount may be missing, or an amount misread."),
      actions: [.setTotal(balance.calculatedTotal)])
  }

  private static func itemsPhrase(for placement: ReceiptBalance.SavingsPlacement) -> String {
    switch (placement.isInItems, placement.isInSubtotal) {
    case (true, false): "The items before savings"
    case (false, true): "The items after savings"
    default: "The items"
    }
  }

  /// The amounts the total is made of, such as "The subtotal, tax, and tip".
  private static func partsPhrase(of draft: ReceiptDraft, balance: ReceiptBalance) -> String {
    var parts = [balance.printedSubtotal == nil ? "items" : "subtotal"]
    if draft.adjustments.contains(.tax) { parts.append("tax") }
    if draft.adjustments.contains(.tip) { parts.append("tip") }
    if draft.adjustments.contains(.savings), balance.subtractsSavingsFromSubtotal {
      parts.append("savings")
    }
    return "The \(parts.formatted(.list(type: .and)))"
  }
}

nonisolated extension ReceiptDraft {
  /// Makes `action`'s fix, besides adding an item, which needs naming first. The subtotal or total
  /// it sets is calculated from then on when that comes to the same amount, so it keeps following
  /// what it's made of. Setting the subtotal to the items leaves an entered total as it is, since
  /// it's the items the subtotal is being matched to; the total is checked against them next.
  public mutating func fix(with action: ReceiptBalanceNotice.Action) {
    var calculated = splitInput
    switch action {
    case .addItem:
      return
    case .setSubtotal(let amount):
      calculated.subtotal = nil
      matchSubtotal(ReceiptBalance(calculated).subtotal == amount ? nil : amount)
    case .setTotal(let amount):
      calculated.total = nil
      setTotal(ReceiptBalance(calculated).total == amount ? nil : amount)
    }
  }
}
