import Foundation
import ReceiptKit

@testable import SplitKit

enum TestError: Error {
  case failed
  case unused
  case deleteFailed
  case restoreFailed
}

extension ParsedReceipt {
  /// A cafe receipt with `items`, by description and line total. The subtotal defaults to what the
  /// items come to, and zero leaves it off the receipt. The total defaults to what the subtotal, or
  /// the items without one, come to with the adjustments.
  static func fixture(
    items: KeyValuePairs<String, Money> = ["Coffee": 10, "Breakfast": 20],
    subtotal: Money? = nil,
    tax: Money = 0,
    tip: Money = 0,
    savings: Money = 0,
    total: Money? = nil
  ) -> ParsedReceipt {
    let itemsTotal = items.reduce(Money.zero) { $0 + $1.value }
    let subtotal = subtotal ?? itemsTotal
    return ParsedReceipt(
      merchantName: "Cafe",
      date: "2026-08-11",
      subtotal: subtotal,
      tax: tax,
      tip: tip,
      savings: savings,
      total: total
        ?? (subtotal > 0 ? subtotal : itemsTotal) + tax + tip - savings,
      currency: "USD",
      items: items.map { ReceiptItem(description: $0.key, quantity: 1, lineTotal: $0.value) })
  }
}

extension ReceiptDraft {
  /// A draft of `ParsedReceipt.fixture` that lists the adjustments in `order`.
  static func fixture(
    items: KeyValuePairs<String, Money> = ["Coffee": 10, "Breakfast": 20],
    subtotal: Money? = nil,
    tax: Money = 0,
    tip: Money = 0,
    savings: Money = 0,
    total: Money? = nil,
    order: [ReceiptTotalAdjustment] = [.tip, .tax, .savings],
    id: UUID = UUID()
  ) -> ReceiptDraft {
    ReceiptDraft(
      receipt: .fixture(
        items: items, subtotal: subtotal, tax: tax, tip: tip, savings: savings, total: total),
      id: id,
      backgroundStyle: .mint,
      adjustmentOrder: order)
  }

  /// The person using the app, who every draft starts with.
  var ownerID: ReceiptParticipant.ID {
    guard let currentUser else {
      preconditionFailure("Every draft starts with the person using the app.")
    }
    return currentUser.id
  }

  /// Adds a person who isn’t linked to a contact.
  @discardableResult
  mutating func addManualParticipant(named name: String) -> ReceiptParticipant {
    addPerson(.fixture(name: name))
  }
}

extension Person {
  static func fixture(
    name: String,
    contactIdentifier: String? = nil
  ) -> Person {
    let date = Date(timeIntervalSince1970: 1)
    return Person(
      id: UUID(),
      createdAt: date,
      updatedAt: date,
      lastIncludedAt: date,
      displayName: name,
      contactIdentifier: contactIdentifier,
      paymentMethods: .init())
  }
}

extension ReceiptBackgroundStyle {
  static let mint = ReceiptBackgroundStyle(primary: .mint, secondary: .blue)
  static let peach = ReceiptBackgroundStyle(primary: .peach, secondary: .rose)
}

extension ReceiptDocument {
  /// A stored receipt that hasn't been read yet.
  static func pending(
    id: UUID = UUID(),
    style: ReceiptBackgroundStyle = .mint,
    capturedAt: Date = Date(timeIntervalSince1970: 1),
    source: ReceiptScan.Source = .documentCamera
  ) -> ReceiptDocument {
    ReceiptDocument(
      schemaVersion: ReceiptDocument.currentSchemaVersion,
      id: id,
      createdAt: Date(timeIntervalSince1970: 1),
      updatedAt: Date(timeIntervalSince1970: 1),
      presentation: .init(backgroundStyle: style),
      scan: .init(capturedAt: capturedAt, source: source, pages: []),
      recognition: .init(status: .pending, contractVersion: 1),
      receipt: nil,
      split: nil)
  }

  /// A stored, unread receipt for `scan`.
  static func pending(for scan: ReceiptScan, style: ReceiptBackgroundStyle = .mint)
    -> ReceiptDocument
  {
    .pending(id: scan.id, style: style, capturedAt: scan.capturedAt, source: scan.source)
  }
}

extension ReceiptBalance {
  /// Whether the items, subtotal, and total all add up.
  var isBalanced: Bool {
    subtotalDifferenceUnits == 0 && totalDifferenceUnits == 0
  }
}
