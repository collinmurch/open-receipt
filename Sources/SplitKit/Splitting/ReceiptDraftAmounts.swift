import Foundation
import ReceiptKit

/// What a draft's amounts come to. Each is worked out from the draft as it is, so none can go
/// stale; a function that needs the balance more than once works it out once and passes it on.
nonisolated extension ReceiptDraft {
  public var normalizedCurrency: String {
    ReceiptCurrency.normalized(currency)
  }

  /// The currency code amounts are formatted with while the entered code may be incomplete.
  public var displayCurrency: String {
    ReceiptCurrency.displayCode(normalizedCurrency, fallback: preferences.currency)
  }

  /// The values the split is worked out from.
  public var splitInput: ReceiptSplitInput {
    ReceiptSplitInput(
      items: items,
      participants: participants,
      subtotal: enteredSubtotal,
      adjustments: adjustments,
      total: enteredTotal,
      currency: displayCurrency,
      adjustmentMethod: adjustmentSplitMethod)
  }

  /// How the receipt's amounts add up.
  public var balance: ReceiptBalance {
    ReceiptBalance(splitInput)
  }

  public var splitCalculation: ReceiptSplitCalculation {
    ReceiptSplitCalculator.calculate(splitInput)
  }

  /// The subtotal the receipt shows: the entered one, or what the items come to.
  public var subtotal: Money {
    balance.subtotal
  }

  /// The total the receipt shows: the entered one, or what the subtotal and adjustments come to.
  public var total: Money {
    balance.total
  }

  public var isSubtotalCalculated: Bool {
    balance.printedSubtotal == nil
  }

  public var isTotalCalculated: Bool {
    balance.printedTotal == nil
  }

  /// What the items' line totals add up to.
  public var itemsTotal: Money {
    items.reduce(.zero) { $0 + $1.lineTotal }
  }

  /// The printed day as the start of that day in UTC, or today when it has none. Show it in UTC,
  /// as `ReceiptLocalDate` reads it, or the device's time zone moves it to another day.
  public var purchaseDate: Date {
    get { ReceiptLocalDate.date(from: date) ?? ReceiptLocalDate.day(of: .now, in: .current) }
    set { date = ReceiptLocalDate.string(from: newValue) }
  }

  /// The first item no one on the receipt shares, which the split can't place yet.
  public var firstUnassignedItemID: ReceiptDraftItem.ID? {
    items.first { participants(assignedTo: $0).isEmpty }?.id
  }

  /// The tax a receipt that doesn't show any most likely charged: what its total has beyond a
  /// printed subtotal that matches the items. `nil` when the subtotal doesn't back that up, since
  /// the difference could then be an item that wasn't read.
  public var impliedTax: Money? {
    let balance = balance
    guard balance.printedSubtotal != nil, balance.subtotalDifferenceUnits == 0,
      balance.totalDifferenceUnits > 0
    else { return nil }
    return balance.totalDifference
  }

  /// The tip a receipt that doesn't show one most likely got: what its printed total has beyond
  /// the printed subtotal and the other adjustments, as when a tip is written in after printing.
  /// `nil` without a printed subtotal, since the difference could then be an item that wasn't
  /// read.
  public var impliedTip: Money? {
    let balance = balance
    guard !adjustments.contains(.tip), balance.printedSubtotal != nil,
      balance.totalDifferenceUnits > 0
    else { return nil }
    return balance.totalDifference
  }

  // MARK: Tips

  /// What the tip is a percentage of: the subtotal, with the tax and savings listed above it.
  /// Savings already in the subtotal are in it wherever they're listed.
  var tipBaseAmount: Money {
    tipBaseAmount(for: tipPercentage)
  }

  /// What a tip of `percentage` is worked out on, or what the tip is a percentage of when it's
  /// `nil`.
  func tipBaseAmount(for percentage: Int?) -> Money {
    let balance = balance
    return tipBaseAmount(at: tipPlacement(for: percentage, balance: balance), balance: balance)
  }

  /// Whether the tip is worked out after tax.
  var isTipAfterTax: Bool {
    adjustmentsAboveTip.contains(.tax)
  }

  /// Whether the tip is worked out after savings, or `nil` when the receipt has none.
  var isTipAfterSavings: Bool? {
    let balance = balance
    return isTipAfterSavings(
      at: tipPlacement(for: tipPercentage, balance: balance), balance: balance)
  }

  /// The suggested tips, as percentages of `tipBaseAmount`, along with the one the tip was chosen
  /// as if it's no longer suggested.
  public var tipPresets: [AdjustmentPreset] {
    var percentages = preferences.suggestedTipPercentages
    if let tipPercentage, !percentages.contains(tipPercentage) {
      percentages = (percentages + [tipPercentage]).sorted()
    }
    let balance = balance
    return percentages.map { percentage in
      let placement = tipPlacement(for: percentage, balance: balance)
      return AdjustmentPreset.percentage(
        percentage, of: tipBaseAmount(at: placement, balance: balance),
        currencyCode: displayCurrency)
    }
  }

  /// The suggested percentage the tip comes to, or `nil` when it's none or more than one of them.
  var suggestedTipPercentage: Int? {
    let units = ReceiptCurrency.minorUnits(tip, code: displayCurrency)
    let matches = tipPresets.filter {
      ReceiptCurrency.minorUnits($0.amount, code: displayCurrency) == units
    }
    return matches.count == 1 ? matches[0].percentage : nil
  }

  /// The line under a tip of `amount` that says what it's a percentage of, for a tip chosen as
  /// `percentage` or entered when it's `nil`.
  public func tipCaption(for amount: Money, percentage: Int?) -> String? {
    let balance = balance
    let placement = tipPlacement(for: percentage, balance: balance)
    return TipBaseCaption.text(
      tip: amount, base: tipBaseAmount(at: placement, balance: balance),
      isAfterTax: adjustments.contains(.tax) ? isTipAfterTax : nil,
      isAfterSavings: isTipAfterSavings(at: placement, balance: balance),
      currencyCode: displayCurrency)
  }

  /// Where savings are read to work out a tip of `percentage`, or an entered tip when it's `nil`.
  /// A tip that follows its base is worked out where the receipt is best explained with the tip
  /// each placement would give, so the tip can't move the base it's a percentage of. A receipt
  /// that adds up works any other percentage out where its tip is now, since its total will
  /// follow the tip.
  func tipPlacement(
    for percentage: Int?, balance: ReceiptBalance? = nil
  ) -> ReceiptBalance.SavingsPlacement {
    let balance = balance ?? self.balance
    guard let percentage else { return balance.placement }
    if percentage != tipPercentage, balance.totalDifferenceUnits == 0 {
      return tipPlacement(for: tipPercentage, balance: balance)
    }
    let input = splitInput
    return ReceiptBalance(input) { placement in
      var input = input
      input.adjustments[.tip] = tipAmount(percentage, at: placement, balance: balance)
      return input
    }.placement
  }

  /// A tip of `percentage` on its base, reading savings at `placement`.
  func tipAmount(
    _ percentage: Int,
    at placement: ReceiptBalance.SavingsPlacement,
    balance: ReceiptBalance? = nil
  ) -> Money {
    AdjustmentPreset.percentage(
      percentage, of: tipBaseAmount(at: placement, balance: balance ?? self.balance),
      currencyCode: displayCurrency
    ).amount
  }

  /// `percentage` percent of the subtotal, rounded to the currency.
  func savingsAmount(_ percentage: Double) -> Money {
    rounded(subtotal * percentage / 100)
  }

  private func tipBaseAmount(
    at placement: ReceiptBalance.SavingsPlacement, balance: ReceiptBalance
  ) -> Money {
    let above = adjustmentsAboveTip
    let tax = above.contains(.tax) ? tax : 0
    let savings =
      above.contains(.savings) && balance.subtractsSavingsFromSubtotal(at: placement) ? savings : 0
    return rounded(balance.subtotal + tax - savings)
  }

  private func isTipAfterSavings(
    at placement: ReceiptBalance.SavingsPlacement, balance: ReceiptBalance
  ) -> Bool? {
    guard savings > 0 else { return nil }
    return adjustmentsAboveTip.contains(.savings)
      || !balance.subtractsSavingsFromSubtotal(at: placement)
  }

  /// The adjustments listed above the tip, which its base includes.
  private var adjustmentsAboveTip: Set<ReceiptTotalAdjustment> {
    Set(adjustmentOrder.prefix { $0 != .tip })
  }

  /// `amount` rounded to the smallest unit of the receipt's currency.
  private func rounded(_ amount: Money) -> Money {
    ReceiptCurrency.rounded(amount, code: displayCurrency)
  }
}
