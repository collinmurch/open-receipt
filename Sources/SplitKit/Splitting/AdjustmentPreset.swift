import Foundation
import ReceiptKit

/// A ready-made amount offered for an adjustment, such as a tip percentage or the tax a total
/// implies.
public nonisolated struct AdjustmentPreset: Hashable, Sendable {
  public let title: String
  public let amount: Money
  /// The percentage of a base the preset is, or `nil` when it isn't one.
  public var percentage: Int? = nil

  public init(title: String, amount: Money, percentage: Int? = nil) {
    self.title = title
    self.amount = amount
    self.percentage = percentage
  }

  /// `percentage` percent of `base`, rounded to the currency.
  public static func percentage(
    _ percentage: Int,
    of base: Money,
    currencyCode: String
  ) -> AdjustmentPreset {
    AdjustmentPreset(
      title: Double(percentage).formatted(.percent.scale(1)),
      amount: ReceiptCurrency.rounded(base * Double(percentage) / 100, code: currencyCode),
      percentage: percentage)
  }
}

/// The line under a tip that says what it's a percentage of, such as "20% of $44.70 before tax".
nonisolated enum TipBaseCaption {
  /// `isAfterTax` and `isAfterSavings` say whether `base` has the receipt's tax added and its
  /// savings taken off, and are `nil` when the receipt has none.
  public static func text(
    tip: Money,
    base: Money,
    isAfterTax: Bool?,
    isAfterSavings: Bool? = nil,
    currencyCode: String
  ) -> String? {
    guard tip > 0, base > 0 else { return nil }
    let percentage = tip.fraction(of: base).formatted(.percent.precision(.fractionLength(0...1)))
    let amount = base.formatted(.currency(code: currencyCode))
    let caption = "\(percentage) of \(amount)"
    guard let phrase = phrase(isAfterTax: isAfterTax, isAfterSavings: isAfterSavings) else {
      return caption
    }
    return "\(caption) \(phrase)"
  }

  private static func phrase(isAfterTax: Bool?, isAfterSavings: Bool?) -> String? {
    switch (isAfterTax, isAfterSavings) {
    case (nil, nil): nil
    case (nil, false): "before savings"
    case (nil, true): "after savings"
    case (false, nil): "before tax"
    case (false, false): "before tax and savings"
    case (false, true): "after savings, before tax"
    case (true, nil): "after tax"
    case (true, true): "after tax and savings"
    case (true, false): "after tax, before savings"
    }
  }
}

nonisolated extension [AdjustmentPreset] {
  /// The preset in the middle, which is chosen to start with.
  public var middle: AdjustmentPreset? {
    isEmpty ? nil : self[count / 2]
  }
}
