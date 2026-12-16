import Foundation
import ReceiptKit

/// One of a receipt's amounts outside its items.
public nonisolated enum ReceiptAmountField: Hashable, Sendable {
  case subtotal
  case adjustment(ReceiptTotalAdjustment)
  case total
}

/// The row a receipt issue is shown beside.
public nonisolated enum ReceiptIssueLocation: Hashable, Sendable {
  case currency
  case item(ReceiptDraftItem.ID)
  case amount(ReceiptAmountField)
}

/// Something on a receipt that needs fixing, shown beside the row it's about.
public nonisolated enum ReceiptIssue: Identifiable, Hashable, Sendable {
  case invalidCurrency
  case missingItemDescription(ReceiptDraftItem.ID)
  case invalidItemQuantity(ReceiptDraftItem.ID)
  case negativeAmount(ReceiptAmountField)
  case zeroTotal

  public var id: Self { self }

  public var location: ReceiptIssueLocation {
    switch self {
    case .invalidCurrency: .currency
    case .missingItemDescription(let id), .invalidItemQuantity(let id): .item(id)
    case .negativeAmount(let field): .amount(field)
    case .zeroTotal: .amount(.total)
    }
  }

  public var message: String {
    switch self {
    case .invalidCurrency: "Choose a currency."
    case .missingItemDescription: "Enter an item name."
    case .invalidItemQuantity: "Quantity must be greater than zero."
    case .negativeAmount(let field): "The \(field.name) can’t be negative."
    case .zeroTotal: "Add items or enter the total."
    }
  }
}

nonisolated extension ReceiptAmountField {
  fileprivate var name: String {
    switch self {
    case .subtotal: "subtotal"
    case .adjustment(.tax): "tax amount"
    case .adjustment(.tip): "tip amount"
    case .adjustment(.savings): "savings amount"
    case .total: "total"
    }
  }
}

nonisolated extension ReceiptDraft {
  /// What needs fixing in the current values. Totals that don't add up aren't an issue, because
  /// the totals section explains them with a `ReceiptBalanceNotice`.
  public var issues: [ReceiptIssue] {
    var issues: [ReceiptIssue] = []
    if !CurrencyCode.isWellFormed(normalizedCurrency) {
      issues.append(.invalidCurrency)
    }
    issues += items.flatMap(\.issues)
    let balance = balance
    issues += amountIssues(balance.subtotal, at: .subtotal)
    for adjustment in ReceiptTotalAdjustment.allCases {
      if let amount = adjustments[adjustment] {
        issues += amountIssues(amount, at: .adjustment(adjustment))
      }
    }
    issues += amountIssues(balance.total, at: .total)
    if balance.total == 0 { issues.append(.zeroTotal) }
    return issues
  }

  private func amountIssues(_ amount: Money, at field: ReceiptAmountField) -> [ReceiptIssue] {
    amount < 0 ? [.negativeAmount(field)] : []
  }
}

nonisolated extension ReceiptDraftItem {
  public var issues: [ReceiptIssue] {
    var issues: [ReceiptIssue] = []
    if description.trimmed.isEmpty {
      issues.append(.missingItemDescription(id))
    }
    if !quantity.isFinite || quantity <= 0 {
      issues.append(.invalidItemQuantity(id))
    }
    return issues
  }
}
