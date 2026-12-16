import Foundation
import ReceiptKit
import Testing

@testable import SplitKit

struct ReceiptItemSweepTests {
  private let alex = UUID()
  private let jordan = UUID()

  @Test func sweepNeedsSelectedPeople() {
    let items = makeItems(count: 2)

    #expect(ReceiptItemSweep(startingAt: items[0].id, in: items, participantIDs: []) == nil)
  }

  @Test func sweepNeedsKnownStartingItem() {
    let items = makeItems(count: 2)

    #expect(ReceiptItemSweep(startingAt: UUID(), in: items, participantIDs: [alex]) == nil)
  }

  @Test func sweepStartingOnUnassignedItemAssigns() throws {
    let items = makeItems(count: 2)

    let sweep = try #require(
      ReceiptItemSweep(startingAt: items[0].id, in: items, participantIDs: [alex]))

    #expect(sweep.assigns)
    #expect(sweep.applied(to: items)[0].participantIDs == [alex])
  }

  @Test func sweepStartingOnAssignedItemRemoves() throws {
    var items = makeItems(count: 2)
    items[0].participantIDs = [alex, jordan]

    let sweep = try #require(
      ReceiptItemSweep(startingAt: items[0].id, in: items, participantIDs: [alex]))

    #expect(!sweep.assigns)
    #expect(sweep.applied(to: items)[0].participantIDs == [jordan])
  }

  @Test func sweepStartingOnPartlyAssignedItemAssigns() throws {
    var items = makeItems(count: 1)
    items[0].participantIDs = [alex]

    let sweep = try #require(
      ReceiptItemSweep(startingAt: items[0].id, in: items, participantIDs: [alex, jordan]))

    #expect(sweep.assigns)
    #expect(sweep.applied(to: items)[0].participantIDs == [alex, jordan])
  }

  @Test func extendingCoversEveryItemBetween() throws {
    let items = makeItems(count: 4)
    var sweep = try #require(
      ReceiptItemSweep(startingAt: items[0].id, in: items, participantIDs: [alex]))

    let changed = sweep.extend(to: items[2].id)

    #expect(changed)

    #expect(Array(sweep.coveredItemIDs) == items[0...2].map(\.id))
    #expect(sweep.applied(to: items).map(\.participantIDs) == [[alex], [alex], [alex], []])
  }

  @Test func extendingUpwardCoversItemsAbove() throws {
    let items = makeItems(count: 3)
    var sweep = try #require(
      ReceiptItemSweep(startingAt: items[2].id, in: items, participantIDs: [alex]))

    _ = sweep.extend(to: items[0].id)

    #expect(Array(sweep.coveredItemIDs) == items.map(\.id))
  }

  @Test func extendingToSameItemReportsNoChange() throws {
    let items = makeItems(count: 2)
    var sweep = try #require(
      ReceiptItemSweep(startingAt: items[0].id, in: items, participantIDs: [alex]))

    let changed = sweep.extend(to: items[0].id)

    #expect(!changed)
  }

  @Test func extendingToUnknownItemReportsNoChange() throws {
    let items = makeItems(count: 2)
    var sweep = try #require(
      ReceiptItemSweep(startingAt: items[0].id, in: items, participantIDs: [alex]))

    let changed = sweep.extend(to: UUID())

    #expect(!changed)
    #expect(Array(sweep.coveredItemIDs) == [items[0].id])
  }

  @Test func pullingBackRestoresUncoveredItems() throws {
    var items = makeItems(count: 3)
    items[2].participantIDs = [jordan]
    var sweep = try #require(
      ReceiptItemSweep(startingAt: items[0].id, in: items, participantIDs: [alex]))
    _ = sweep.extend(to: items[2].id)
    let swept = sweep.applied(to: items)

    _ = sweep.extend(to: items[0].id)

    #expect(sweep.applied(to: swept).map(\.participantIDs) == [[alex], [], [jordan]])
  }

  @Test func removingKeepsOtherPeople() throws {
    var items = makeItems(count: 2)
    items[0].participantIDs = [alex]
    items[1].participantIDs = [alex, jordan]
    var sweep = try #require(
      ReceiptItemSweep(startingAt: items[0].id, in: items, participantIDs: [alex]))

    _ = sweep.extend(to: items[1].id)

    #expect(sweep.applied(to: items).map(\.participantIDs) == [[], [jordan]])
  }

  @Test func itemsAddedAfterStartAreLeftAlone() throws {
    let items = makeItems(count: 1)
    let sweep = try #require(
      ReceiptItemSweep(startingAt: items[0].id, in: items, participantIDs: [alex]))
    let added = makeItems(count: 1)[0]

    #expect(sweep.applied(to: items + [added]).last == added)
  }

  @Test func draftApplyAssignsSweptItems() throws {
    var draft = ReceiptDraft(
      receipt: ParsedReceipt(
        items: [
          ReceiptItem(description: "Tea", quantity: 1, lineTotal: 3),
          ReceiptItem(description: "Scone", quantity: 1, lineTotal: 4),
        ]))
    let ownerID = try #require(draft.currentUser?.id)
    var sweep = try #require(
      ReceiptItemSweep(startingAt: draft.items[0].id, in: draft.items, participantIDs: [ownerID]))
    _ = sweep.extend(to: draft.items[1].id)

    draft.apply(sweep)

    #expect(draft.items.map(\.participantIDs) == [[ownerID], [ownerID]])
  }

  @Test func draftReapplyingSameSweepLeavesItEqual() throws {
    var draft = ReceiptDraft(
      receipt: ParsedReceipt(items: [ReceiptItem(description: "Tea", quantity: 1, lineTotal: 3)]))
    let ownerID = try #require(draft.currentUser?.id)
    let sweep = try #require(
      ReceiptItemSweep(startingAt: draft.items[0].id, in: draft.items, participantIDs: [ownerID]))
    draft.apply(sweep)
    let before = draft

    draft.apply(sweep)

    #expect(draft == before)
  }

  private func makeItems(count: Int) -> [ReceiptDraftItem] {
    (0..<count).map { index in
      ReceiptDraftItem(
        id: UUID(), description: "Item \(index)", quantity: 1, lineTotal: 1, participantIDs: [])
    }
  }
}
