import Foundation
import ReceiptKit

public nonisolated struct ReceiptItemShare: Identifiable, Equatable, Sendable {
  public let itemID: ReceiptDraftItem.ID
  public let description: String
  public let quantity: Double
  public let fraction: Double
  /// How many people the item is split between, counting this one.
  let sharerCount: Int
  public let amount: Money
  /// What the whole line comes to, before it's split.
  public let lineTotal: Money

  public var id: ReceiptDraftItem.ID { itemID }

  /// The person's part of the item's quantity when it's a whole number of them, as 2 of 4
  /// drinks shared by two, or `nil` for a part such as a third of a dish or a weight.
  var wholePortion: Int? {
    let portion = quantity * fraction
    let whole = portion.rounded()
    guard portion.isFinite, whole >= 1, abs(portion - whole) < 1e-9 else { return nil }
    return Int(whole)
  }

  /// What the person's line says under the item, from their side: "1 of 2 · $24.00 total" or
  /// "Split 3 ways · $30.00 total" when it's shared, "Quantity 2" when it's theirs alone, and
  /// `nil` for one item of their own.
  public func detailText(currency: String) -> String? {
    guard sharerCount > 1 else {
      return quantity == 1 ? nil : "Quantity \(quantity.formatted(.quantity))"
    }
    let whole = "\(lineTotal.formatted(.currency(code: currency))) total"
    guard let wholePortion else { return "Split \(sharerCount) ways · \(whole)" }
    return "\(wholePortion) of \(quantity.formatted(.quantity)) · \(whole)"
  }
}

public nonisolated struct ReceiptAdjustmentShare: Identifiable, Equatable, Sendable {
  public let id: String
  public let title: String
  public let fraction: Double
  public let amount: Money
  /// What the whole adjustment comes to, before it's split.
  public let totalAmount: Money
}

public nonisolated struct ReceiptParticipantShare: Identifiable, Equatable, Sendable {
  public let participant: ReceiptParticipant
  public let items: [ReceiptItemShare]
  public let adjustments: [ReceiptAdjustmentShare]
  /// What the share comes to, in the currency's smallest unit.
  public let units: Int
  /// What the share comes to.
  public let total: Money

  public var id: ReceiptParticipant.ID { participant.id }

  /// How many items the share includes, counting the part of each item's quantity that's the
  /// person's own, as 2 of 4 drinks shared by two. A part that isn't a whole number, such as a
  /// third of a dish or a weight, counts as one item.
  public var itemCount: Int {
    items.reduce(0) { $0 + ($1.wholePortion ?? 1) }
  }

  /// How many items the share includes, such as "3 items".
  public var itemCountText: String {
    String(inflecting: "^[\(itemCount) item](inflect: true)")
  }
}

/// The values a receipt's split is worked out from.
public nonisolated struct ReceiptSplitInput: Sendable {
  public var items: [ReceiptDraftItem]
  public var participants: [ReceiptParticipant]
  /// The subtotal printed on the receipt or entered, or `nil` (or zero) when it's calculated
  /// from the items.
  public var subtotal: Money?
  public var adjustments: ReceiptTotalAdjustments
  /// The total printed on the receipt or entered, or `nil` (or zero) when it's calculated.
  public var total: Money?
  /// The currency whose smallest unit amounts are split in.
  public var currency: String
  public var adjustmentMethod: ReceiptAdjustmentSplitMethod
}

public nonisolated struct ReceiptSplitCalculation: Sendable {
  public let participantShares: [ReceiptParticipantShare]
  /// Each participant's share total, by participant.
  public let amountsOwed: [ReceiptParticipant.ID: Money]
  public let unassignedItemCount: Int
}

public nonisolated enum ReceiptSplitCalculator {
  /// Splits `input` in whole units of its currency, so every share is an amount that can be paid
  /// and the shares add up to exactly what was split. `balance` is `input`'s balance, when it's
  /// already known.
  public static func calculate(
    _ input: ReceiptSplitInput, balance: ReceiptBalance? = nil
  ) -> ReceiptSplitCalculation {
    assert(balance == nil || balance == ReceiptBalance(input), "The balance is the input's")
    let currency = input.currency
    let participants = input.participants
    func units(_ amount: Money) -> Int {
      ReceiptCurrency.minorUnits(amount, code: currency)
    }
    func amount(_ units: Int) -> Money {
      ReceiptCurrency.amount(minorUnits: units, code: currency)
    }

    // Unassigned items are held by one more participant, past the real ones, so they keep their
    // part of the shared amounts until they're assigned.
    let unassigned = participants.count
    let itemLines = input.items.compactMap { item -> (item: ReceiptDraftItem, line: Line)? in
      let sharers = participants.indices.filter {
        item.participantIDs.contains(participants[$0].id)
      }
      let weights = (sharers.isEmpty ? [unassigned] : sharers).map { ($0, Int128(1)) }
      return Line(units: units(item.lineTotal), weights: weights).map { (item, $0) }
    }
    let weights = adjustmentWeights(
      itemLines.map(\.line), participantCount: participants.count, method: input.adjustmentMethod)
    let componentLines = adjustmentComponents(of: input, balance: balance ?? ReceiptBalance(input))
      .compactMap { component -> (component: AdjustmentComponent, line: Line)? in
        Line(units: component.units, weights: weights).map { (component, $0) }
      }
    let allocation = SplitRounding.allocate(
      itemLines.map(\.line) + componentLines.map(\.line),
      participantCount: participants.count + 1,
      last: participants.firstIndex { $0.source.isCurrentUser })

    var itemShares = Array(repeating: [ReceiptItemShare](), count: participants.count)
    var adjustmentShares = Array(repeating: [ReceiptAdjustmentShare](), count: participants.count)
    var totals = Array(repeating: 0, count: participants.count)
    for ((item, line), lineUnits) in zip(itemLines, allocation) {
      for (index, share) in line.shares.enumerated() where share.participant != unassigned {
        itemShares[share.participant].append(
          ReceiptItemShare(
            itemID: item.id,
            description: item.description,
            quantity: item.quantity,
            fraction: line.fraction(at: index),
            sharerCount: line.shares.count,
            amount: amount(lineUnits[index]),
            lineTotal: amount(line.units)))
        totals[share.participant] += lineUnits[index]
      }
    }
    for ((component, line), lineUnits) in zip(componentLines, allocation.dropFirst(itemLines.count))
    {
      for (index, share) in line.shares.enumerated() where share.participant != unassigned {
        adjustmentShares[share.participant].append(
          ReceiptAdjustmentShare(
            id: component.id,
            title: component.title,
            fraction: line.fraction(at: index),
            amount: amount(lineUnits[index]),
            totalAmount: amount(component.units)))
        totals[share.participant] += lineUnits[index]
      }
    }

    let shares = participants.indices.map { index in
      ReceiptParticipantShare(
        participant: participants[index],
        items: itemShares[index],
        adjustments: adjustmentShares[index],
        units: totals[index],
        total: amount(totals[index]))
    }
    return ReceiptSplitCalculation(
      participantShares: shares,
      amountsOwed: Dictionary(
        shares.map { ($0.id, $0.total) }, uniquingKeysWith: { first, _ in first }),
      unassignedItemCount: itemLines.count { $0.line.shares[0].participant == unassigned })
  }

  private typealias Line = SplitRounding.Line

  /// How the shared amounts are weighted: by what each participant's items come to, unassigned
  /// ones included, or evenly. A proportional split with no positive item subtotals to follow is
  /// even, so the shared amounts are still paid. Item subtotals are counted over a common
  /// denominator, so they stay whole.
  private static func adjustmentWeights(
    _ itemLines: [Line],
    participantCount: Int,
    method: ReceiptAdjustmentSplitMethod
  ) -> [(participant: Int, weight: Int128)] {
    let even = (0..<participantCount).map { ($0, Int128(1)) }
    guard method == .proportional else { return even }
    let denominator = SplitRounding.commonDenominator(of: itemLines)
    var subtotals = Array(repeating: Int128(0), count: participantCount + 1)
    for line in itemLines {
      for share in line.shares {
        subtotals[share.participant] +=
          Int128(line.units) * share.weight * (denominator / line.totalWeight)
      }
    }
    return subtotals.contains { $0 > 0 } ? subtotals.enumerated().map { ($0, $1) } : even
  }

  /// The amounts between the items and the total that everyone shares: a printed subtotal that
  /// differs from the items, each adjustment, and anything else the total includes. Savings
  /// already taken off the item prices aren't taken off again. Together with the items they add
  /// up to exactly the total.
  private static func adjustmentComponents(
    of input: ReceiptSplitInput, balance: ReceiptBalance
  ) -> [AdjustmentComponent] {
    let adjustments = ReceiptTotalAdjustment.allCases.compactMap {
      adjustment -> AdjustmentComponent? in
      if adjustment == .savings, !balance.subtractsSavingsFromItems { return nil }
      return AdjustmentComponent(
        id: adjustment.rawValue,
        title: adjustment.title,
        units: ReceiptCurrency.minorUnits(
          input.adjustments.signedAmount(of: adjustment), code: input.currency))
    }
    let components =
      [
        AdjustmentComponent(
          id: "subtotal-adjustment", title: "Subtotal adjustment",
          units: balance.subtotalDifferenceUnits)
      ] + adjustments + [
        AdjustmentComponent(id: "other", title: "Other", units: balance.totalDifferenceUnits)
      ]
    return components.filter { $0.units != 0 }
  }

  private struct AdjustmentComponent {
    let id: String
    let title: String
    let units: Int
  }
}
