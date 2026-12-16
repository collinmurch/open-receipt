/// What a person has chosen for receipts: how tax and tip are split, what tips are suggested as
/// a percentage of and which percentages, and the currency a receipt without a valid one is in.
/// A draft keeps the preferences it was made with, so nothing about it reads them again.
public nonisolated struct ReceiptPreferences: Equatable, Sendable {
  public var adjustmentSplitMethod: ReceiptAdjustmentSplitMethod
  public var tipBase: TipBase
  /// The tips offered, as percentages, lowest first and without repeats.
  public var suggestedTipPercentages: [Int]
  public var currency: String

  public init(
    adjustmentSplitMethod: ReceiptAdjustmentSplitMethod,
    tipBase: TipBase,
    suggestedTipPercentages: [Int],
    currency: String
  ) {
    self.adjustmentSplitMethod = adjustmentSplitMethod
    self.tipBase = tipBase
    self.suggestedTipPercentages = Array(Set(suggestedTipPercentages)).sorted()
    self.currency = currency
  }

  /// What everyone starts with.
  public static let standard = ReceiptPreferences(
    adjustmentSplitMethod: .proportional, tipBase: .beforeTax,
    suggestedTipPercentages: [18, 20, 22], currency: "USD")
}

/// What suggested tips are a percentage of.
public nonisolated enum TipBase: String, CaseIterable, Codable, Identifiable, Sendable {
  case beforeTax
  case afterTax

  public var id: Self { self }

  public var title: String {
    switch self {
    case .beforeTax: "Before Tax"
    case .afterTax: "After Tax"
    }
  }
}
