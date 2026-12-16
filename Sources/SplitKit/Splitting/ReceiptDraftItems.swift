import Foundation
import ReceiptKit

/// Adding, splitting, and sharing a draft's items.
nonisolated extension ReceiptDraft {
  public mutating func addItem(lineTotal: Money = 0) -> ReceiptDraftItem.ID {
    let item = ReceiptDraftItem(
      item: ReceiptItem(description: "", quantity: 1, lineTotal: lineTotal))
    items.append(item)
    return item.id
  }

  public mutating func removeItem(id: ReceiptDraftItem.ID) {
    items.removeAll { $0.id == id }
  }

  /// Shares the item with `participantIDs`, or stops sharing it with them when they all share it
  /// already. Anyone not on the receipt is ignored.
  public mutating func toggleAssignment(
    of participantIDs: Set<ReceiptParticipant.ID>, to itemID: ReceiptDraftItem.ID
  ) {
    let validParticipantIDs = participantIDs.intersection(participants.map(\.id))
    guard !validParticipantIDs.isEmpty,
      let itemIndex = items.firstIndex(where: { $0.id == itemID })
    else { return }

    if validParticipantIDs.isSubset(of: items[itemIndex].participantIDs) {
      items[itemIndex].participantIDs.subtract(validParticipantIDs)
    } else {
      items[itemIndex].participantIDs.formUnion(validParticipantIDs)
    }
  }

  public mutating func clearAssignments(of itemID: ReceiptDraftItem.ID) {
    guard let itemIndex = items.firstIndex(where: { $0.id == itemID }),
      !items[itemIndex].participantIDs.isEmpty
    else { return }
    items[itemIndex].participantIDs = []
  }

  /// Applies `sweep`'s assignments in one change, so the split recalculates once per step.
  mutating func apply(_ sweep: ReceiptItemSweep) {
    let swept = sweep.applied(to: items)
    if swept != items { items = swept }
  }

  /// Replaces an item with `count` items named "Name (n/count)" whose line totals sum to the
  /// original, with any leftover units of the currency assigned to the first items. Splitting a
  /// part of an earlier split keeps that split's origin, so recombining restores the whole item.
  @discardableResult
  public mutating func splitItem(id: ReceiptDraftItem.ID, into count: Int) -> [ReceiptDraftItem.ID]
  {
    guard count > 1, let index = items.firstIndex(where: { $0.id == id }) else { return [] }
    let item = items[index]
    let name = item.description.trimmed
    let origin = item.splitOrigin ?? ReceiptDraftItem.SplitOrigin(id: item.id, description: name)
    let lineTotals = Self.splitLineTotals(item.lineTotal, into: count, currency: displayCurrency)
    let splitItems = lineTotals.enumerated().map { offset, lineTotal in
      ReceiptDraftItem(
        id: UUID(),
        description: "\(name) (\(offset + 1)/\(count))",
        quantity: item.quantity / Double(count),
        lineTotal: lineTotal,
        participantIDs: item.participantIDs,
        splitOrigin: origin)
    }
    items.replaceSubrange(index...index, with: splitItems)
    return splitItems.map(\.id)
  }

  /// The line totals of `count` items split from one of `lineTotal`: equal parts in `currency`'s
  /// smallest unit, with any leftover units going one each to the first parts.
  public static func splitLineTotals(_ lineTotal: Money, into count: Int, currency: String)
    -> [Money]
  {
    guard count > 0 else { return [] }
    let totalUnits = ReceiptCurrency.minorUnits(lineTotal, code: currency)
    let baseUnits = totalUnits / count
    let remainderUnits = totalUnits - baseUnits * count
    return (0..<count).map { offset in
      let extraUnits = offset < abs(remainderUnits) ? remainderUnits.signum() : 0
      return ReceiptCurrency.amount(minorUnits: baseUnits + extraUnits, code: currency)
    }
  }

  /// The items split from the same item as `id`, including it, in receipt order. Empty when `id`
  /// wasn't split from anything or its other parts have all been deleted.
  public func splitParts(of id: ReceiptDraftItem.ID) -> [ReceiptDraftItem] {
    guard let origin = items.first(where: { $0.id == id })?.splitOrigin else { return [] }
    let parts = items.filter { $0.splitOrigin?.id == origin.id }
    return parts.count > 1 ? parts : []
  }

  /// The people recombining `id` would share the whole item evenly between, when its parts aren't
  /// all shared by the same people, so recombining changes what they pay. `nil` when it doesn't.
  public func recombinedSharers(of id: ReceiptDraftItem.ID) -> [ReceiptParticipant]? {
    let parts = splitParts(of: id)
    guard let first = parts.first,
      parts.contains(where: { $0.participantIDs != first.participantIDs })
    else { return nil }
    let sharerIDs = parts.reduce(into: Set()) { $0.formUnion($1.participantIDs) }
    return participants.filter { sharerIDs.contains($0.id) }
  }

  /// Replaces the parts split from the same item as `id` with one item, under the original's name
  /// and identifier, where the first part was. It totals what the parts total now and is shared by
  /// everyone sharing any of them.
  @discardableResult
  public mutating func recombineItem(id: ReceiptDraftItem.ID) -> ReceiptDraftItem.ID? {
    let parts = splitParts(of: id)
    guard let origin = parts.first?.splitOrigin,
      let index = items.firstIndex(where: { $0.id == parts[0].id })
    else { return nil }
    let quantity = parts.reduce(0) { $0 + $1.quantity }
    let combined = ReceiptDraftItem(
      id: origin.id,
      description: origin.description,
      // Splitting divides the quantity, so adding the parts back can leave float noise.
      quantity: (quantity * Self.quantityPrecision).rounded() / Self.quantityPrecision,
      lineTotal: parts.reduce(.zero) { $0 + $1.lineTotal },
      participantIDs: parts.reduce(into: []) { $0.formUnion($1.participantIDs) })
    let partIDs = Set(parts.map(\.id))
    var items = items
    items.removeAll { partIDs.contains($0.id) }
    items.insert(combined, at: index)
    self.items = items
    return combined.id
  }

  private static let quantityPrecision = 1_000_000.0
}
