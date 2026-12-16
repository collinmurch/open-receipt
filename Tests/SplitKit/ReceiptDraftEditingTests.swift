import Foundation
import ReceiptKit
import Testing

@testable import SplitKit

struct ReceiptDraftEditingTests {
  @Test func purchaseDateReadsStoredReceiptDate() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    let components = ReceiptLocalDate.calendar.dateComponents(
      [.year, .month, .day], from: draft.purchaseDate)

    #expect(components.year == 2026)
    #expect(components.month == 8)
    #expect(components.day == 11)
  }

  @Test func purchaseDateWritesStorageFormat() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let selectedDate = try #require(
      ReceiptLocalDate.calendar.date(from: DateComponents(year: 2027, month: 2, day: 3)))

    draft.purchaseDate = selectedDate

    #expect(draft.date == "2027-02-03")
  }

  @Test func purchaseDateWithoutADayIsTodayHere() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.date = ""

    #expect(
      ReceiptLocalDate.string(from: draft.purchaseDate)
        == ReceiptLocalDate.string(from: .now, in: .current))
  }

  @Test func normalizeTrimsEditableText() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.merchantName = "  Market  "
    draft.date = "  2026-08-11  "
    draft.currency = " eur "
    draft.items[0].description = "  Tea  "

    draft.normalizeEditableFields()

    #expect(draft.merchantName == "Market")
    #expect(draft.date == "2026-08-11")
    #expect(draft.currency == "EUR")
    #expect(draft.items[0].description == "Tea")
  }

  @Test func addItemUsesSafeDefaults() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    let id = draft.addItem()

    let item = try #require(draft.items.first { $0.id == id })
    #expect(item.description == "")
    #expect(item.quantity == 1)
    #expect(item.lineTotal == 0)
    #expect(item.participantIDs.isEmpty)
  }

  @Test func removeItemRemovesOnlySelectedItem() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let addedID = draft.addItem()

    draft.removeItem(id: addedID)

    #expect(draft.items.count == 1)
    #expect(draft.items[0].description == "Coffee")
  }

  @Test func splitItemCreatesRequestedNumberOfItems() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.splitItem(id: draft.items[0].id, into: 3)

    #expect(draft.items.count == 3)
  }

  @Test func splitItemNamesEachPart() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.splitItem(id: draft.items[0].id, into: 3)

    #expect(draft.items.map(\.description) == ["Coffee (1/3)", "Coffee (2/3)", "Coffee (3/3)"])
  }

  @Test func splitItemDividesQuantity() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.items[0].quantity = 3

    draft.splitItem(id: draft.items[0].id, into: 3)

    #expect(draft.items.map(\.quantity) == [1, 1, 1])
  }

  @Test func splitSingleQuantityItemProducesFractionalQuantities() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.splitItem(id: draft.items[0].id, into: 2)

    #expect(draft.items.map(\.quantity) == [0.5, 0.5])
  }

  @Test func splitItemDividesLineTotalEvenly() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.splitItem(id: draft.items[0].id, into: 2)

    #expect(draft.items.map(\.lineTotal) == [2.25, 2.25])
  }

  @Test func splitItemAssignsLeftoverCentsToFirstItems() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.items[0].lineTotal = 10

    draft.splitItem(id: draft.items[0].id, into: 3)

    #expect(draft.items.map(\.lineTotal) == [3.34, 3.33, 3.33])
  }

  @Test func splitNegativeItemPreservesTotal() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.items[0].lineTotal = -1

    draft.splitItem(id: draft.items[0].id, into: 3)

    #expect(draft.items.map(\.lineTotal) == [-0.34, -0.33, -0.33])
  }

  @Test func splitItemKeepsParticipantAssignments() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participantID = draft.ownerID
    draft.items[0].participantIDs = [participantID]

    draft.splitItem(id: draft.items[0].id, into: 2)

    #expect(draft.items.allSatisfy { $0.participantIDs == [participantID] })
  }

  @Test func splitItemKeepsPositionAmongItems() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let addedID = draft.addItem()
    draft.items[1].description = "Bagel"

    draft.splitItem(id: draft.items[0].id, into: 2)

    #expect(draft.items.map(\.description) == ["Coffee (1/2)", "Coffee (2/2)", "Bagel"])
    #expect(draft.items.last?.id == addedID)
  }

  @Test func splitItemIgnoresCountBelowTwo() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    let ids = draft.splitItem(id: draft.items[0].id, into: 1)

    #expect(ids.isEmpty)
    #expect(draft.items.map(\.description) == ["Coffee"])
  }

  @Test func addAdjustmentIncludesZeroValue() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.addAdjustment(.tax)

    #expect(draft.adjustments.contains(.tax))
    #expect(draft.tax == 0)
  }

  @Test func removeAdjustmentClearsItsValue() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.addAdjustment(.tip)
    draft.tip = 5

    draft.removeAdjustment(.tip)

    #expect(!draft.adjustments.contains(.tip))
    #expect(draft.tip == 0)
  }

  @Test func savingsPercentageUpdatesDollarSavings() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.savingsPercentage = 20

    #expect(draft.savings == 0.90)
    #expect(draft.savingsPercentage == 20)
  }

  @Test func savingsPercentageRoundsSavingsToCents() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.savingsPercentage = 18.5

    #expect(draft.savings == 0.83)
  }

  @Test func savingsPercentageIsOfPrintedSubtotal() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.setSubtotal(10)

    draft.savingsPercentage = 20

    #expect(draft.savings == 2)
  }

  @Test func savingsPercentageIsAtMostAll() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.savingsPercentage = 150

    #expect(draft.savings == 4.50)
  }

  @Test func savingsPercentageFollowsSubtotal() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.savingsPercentage = 10

    draft.setSubtotal(20)

    #expect(draft.savings == 2)
    #expect(draft.savingsPercentage == 10)
  }

  @Test func savingsPercentageFollowsItems() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], subtotal: 0)
    draft.savingsPercentage = 10

    draft.items[0].lineTotal = 30

    #expect(draft.savings == 3)
  }

  @Test func savingsAmountStopsFollowingPercentage() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], subtotal: 0)
    draft.savingsPercentage = 10
    draft.savings = 1

    draft.items[0].lineTotal = 30

    #expect(draft.savings == 1)
    #expect(!draft.isSavingsPercentage)
  }

  @Test func switchingSavingsToPercentageKeepsTheirShare() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 10], subtotal: 0)
    draft.addAdjustment(.savings, amount: 1)

    draft.isSavingsPercentage = true
    draft.items[0].lineTotal = 20

    #expect(draft.savings == 2)
  }

  @Test func switchingSavingsToAmountKeepsTheirAmount() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 10], subtotal: 0)
    draft.savingsPercentage = 10

    draft.isSavingsPercentage = false
    draft.items[0].lineTotal = 20

    #expect(draft.savings == 1)
  }

  @Test func removingSavingsForgetsTheirPercentage() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 10])
    draft.savingsPercentage = 10

    draft.removeAdjustment(.savings)

    #expect(!draft.isSavingsPercentage)
  }

  @Test func savingsPercentageIsNeverNegative() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.savingsPercentage = -10

    #expect(draft.savings == 0)
  }

  @Test func splitPartsListsEveryPartOfTheSplit() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    let ids = draft.splitItem(id: draft.items[0].id, into: 3)

    #expect(draft.splitParts(of: ids[1]).map(\.id) == ids)
  }

  @Test func splitPartsIsEmptyForAnItemThatWasntSplit() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    #expect(draft.splitParts(of: draft.items[0].id).isEmpty)
  }

  @Test func splitPartsIsEmptyOnceTheOtherPartsAreDeleted() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let ids = draft.splitItem(id: draft.items[0].id, into: 2)

    draft.removeItem(id: ids[1])

    #expect(draft.splitParts(of: ids[0]).isEmpty)
  }

  @Test func renamedPartsStillRecombine() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let ids = draft.splitItem(id: draft.items[0].id, into: 2)
    draft.items[0].description = "Sam's coffee"
    draft.items[1].description = "Alex's coffee"

    draft.recombineItem(id: ids[0])

    #expect(draft.items.map(\.description) == ["Coffee"])
  }

  @Test func identicallyNamedItemsDontRecombine() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let ids = draft.splitItem(id: draft.items[0].id, into: 2)
    let addedID = draft.addItem(lineTotal: 2)
    draft.items[2].description = "Coffee (1/2)"

    draft.recombineItem(id: ids[0])

    #expect(draft.items.map(\.description) == ["Coffee", "Coffee (1/2)"])
    #expect(draft.items.last?.id == addedID)
  }

  @Test func recombineRestoresTheOriginalItem() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let originalID = draft.items[0].id
    let ids = draft.splitItem(id: originalID, into: 3)

    draft.recombineItem(id: ids[2])

    let item = try #require(draft.items.first)
    #expect(draft.items.count == 1)
    #expect(item.id == originalID)
    #expect(item.description == "Coffee")
    #expect(item.quantity == 1)
    #expect(item.lineTotal == 4.5)
    #expect(item.splitOrigin == nil)
  }

  @Test func recombineTotalsWhatThePartsTotalNow() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let ids = draft.splitItem(id: draft.items[0].id, into: 2)
    draft.items[1].lineTotal = 3

    draft.recombineItem(id: ids[0])

    #expect(draft.items.map(\.lineTotal) == [5.25])
  }

  @Test func recombineSharesWithEveryoneSharingAPart() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let sam = draft.addManualParticipant(named: "Sam")
    let ids = draft.splitItem(id: draft.items[0].id, into: 2)
    draft.items[0].participantIDs = [draft.ownerID]
    draft.items[1].participantIDs = [sam.id]

    draft.recombineItem(id: ids[1])

    #expect(draft.items[0].participantIDs == [draft.ownerID, sam.id])
  }

  @Test func recombiningPartsSharedAlikeChangesNoShares() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let sam = draft.addManualParticipant(named: "Sam")
    draft.items[0].participantIDs = [draft.ownerID, sam.id]
    let ids = draft.splitItem(id: draft.items[0].id, into: 2)

    #expect(draft.recombinedSharers(of: ids[0]) == nil)
  }

  @Test func recombiningPartsSharedByDifferentPeopleNamesEveryone() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let sam = draft.addManualParticipant(named: "Sam")
    let ids = draft.splitItem(id: draft.items[0].id, into: 2)
    draft.items[1].participantIDs = [sam.id]
    draft.items[0].participantIDs = [draft.ownerID]

    #expect(draft.recombinedSharers(of: ids[0])?.map(\.id) == [draft.ownerID, sam.id])
  }

  @Test func recombiningWithAnUnassignedPartChangesShares() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let ids = draft.splitItem(id: draft.items[0].id, into: 2)
    draft.items[0].participantIDs = [draft.ownerID]

    #expect(draft.recombinedSharers(of: ids[1])?.map(\.id) == [draft.ownerID])
  }

  @Test func splitLineTotalsGiveLeftoverUnitsToTheFirstParts() {
    #expect(
      ReceiptDraft.splitLineTotals(925, into: 3, currency: "USD") == [308.34, 308.33, 308.33])
  }

  @Test func splitLineTotalsOfANegativeAmountAddUp() {
    #expect(ReceiptDraft.splitLineTotals(-1, into: 3, currency: "USD") == [-0.34, -0.33, -0.33])
  }

  @Test func recombineKeepsPositionAmongItems() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    _ = draft.addItem()
    draft.items[1].description = "Bagel"
    let ids = draft.splitItem(id: draft.items[0].id, into: 2)

    draft.recombineItem(id: ids[1])

    #expect(draft.items.map(\.description) == ["Coffee", "Bagel"])
  }

  @Test func recombiningAPartSplitAgainRestoresTheWholeItem() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let ids = draft.splitItem(id: draft.items[0].id, into: 2)
    let parts = draft.splitItem(id: ids[0], into: 3)

    draft.recombineItem(id: parts[0])

    #expect(draft.items.map(\.description) == ["Coffee"])
    #expect(draft.items.map(\.lineTotal) == [4.5])
    #expect(draft.items.map(\.quantity) == [1])
  }

  @Test func recombineIgnoresAnItemThatWasntSplit() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    #expect(draft.recombineItem(id: draft.items[0].id) == nil)
    #expect(draft.items.map(\.description) == ["Coffee"])
  }

  @Test func splitItemInYenUsesWholeYen() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.currency = "JPY"
    draft.items[0].lineTotal = 1000

    draft.splitItem(id: draft.items[0].id, into: 3)

    #expect(draft.items.map(\.lineTotal) == [334, 333, 333])
  }

  @Test func normalizingCleanFieldsLeavesTheDraftEqual() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let before = draft

    draft.normalizeEditableFields()

    #expect(draft == before)
  }
}
