import ReceiptKit
import XCTest

@testable import open_receipt

/// A subtotal or total is either calculated from what it's made of, or entered: printed on the
/// receipt or typed in. Calculated amounts follow every change; entered ones only move with a tax,
/// tip, or savings change while they add up, and never with the items.
@MainActor
final class ReceiptDraftCalculatedAmountsTests: XCTestCase {
  // MARK: Manual receipts

  func testManualReceiptStartsWithCalculatedAmounts() {
    let draft = Self.manualDraft()

    XCTAssertTrue(draft.isSubtotalCalculated)
    XCTAssertTrue(draft.isTotalCalculated)
  }

  func testAddingAnItemRaisesTheSubtotal() {
    let draft = Self.manualDraft()

    _ = draft.addItem(lineTotal: 10)

    XCTAssertEqual(draft.subtotal, 10)
  }

  func testAddingAnItemRaisesTheTotal() {
    let draft = Self.manualDraft()

    _ = draft.addItem(lineTotal: 10)

    XCTAssertEqual(draft.total, 10)
  }

  func testEditingAnItemsPriceMovesTheTotal() {
    let draft = Self.manualDraft(items: [10, 5])

    draft.items[0].lineTotal = 12

    XCTAssertEqual(draft.subtotal, 17)
    XCTAssertEqual(draft.total, 17)
  }

  func testRemovingAnItemLowersTheTotal() {
    let draft = Self.manualDraft(items: [10, 5])

    draft.removeItem(id: draft.items[1].id)

    XCTAssertEqual(draft.total, 10)
  }

  func testSplittingAnItemKeepsTheTotal() {
    let draft = Self.manualDraft(items: [10])

    draft.splitItem(id: draft.items[0].id, into: 3)

    XCTAssertEqual(draft.total, 10)
  }

  func testANegativeItemLowersTheTotal() {
    let draft = Self.manualDraft(items: [10])

    _ = draft.addItem(lineTotal: -2)

    XCTAssertEqual(draft.total, 8)
  }

  func testTaxAddsToTheTotal() {
    let draft = Self.manualDraft(items: [10])

    draft.addAdjustment(.tax, amount: 0.80)

    XCTAssertEqual(draft.total, 10.80)
  }

  func testTaxKeepsTheTotalCalculated() {
    let draft = Self.manualDraft(items: [10])

    draft.addAdjustment(.tax, amount: 0.80)

    XCTAssertTrue(draft.isTotalCalculated)
  }

  func testSavingsComeOffTheTotal() {
    let draft = Self.manualDraft(items: [10])

    draft.addAdjustment(.savings, amount: 2)

    XCTAssertEqual(draft.total, 8)
  }

  func testRemovingTaxLowersTheTotal() {
    let draft = Self.manualDraft(items: [10])
    draft.addAdjustment(.tax, amount: 0.80)

    draft.removeAdjustment(.tax)

    XCTAssertEqual(draft.total, 10)
  }

  func testItemsAddedAfterTaxRaiseTheTotal() {
    let draft = Self.manualDraft(items: [10])
    draft.addAdjustment(.tax, amount: 0.80)

    _ = draft.addItem(lineTotal: 5)

    XCTAssertEqual(draft.total, 15.80)
  }

  func testTipPercentageFollowsNewItemsIntoTheTotal() {
    let draft = Self.manualDraft(items: [10])
    draft.setTipPercentage(20)

    _ = draft.addItem(lineTotal: 10)

    XCTAssertEqual(draft.tip, 4)
    XCTAssertEqual(draft.total, 24)
  }

  func testManualReceiptAddsUpAfterEveryChange() {
    let draft = Self.manualDraft(items: [10, 5])
    draft.addAdjustment(.tax, amount: 1.20)
    draft.setTipPercentage(18)
    draft.items[1].lineTotal = 7
    draft.removeItem(id: draft.items[0].id)

    XCTAssertTrue(draft.balance.isBalanced)
    XCTAssertNil(ReceiptBalanceNotice.notice(for: draft))
  }

  func testAnEmptyManualReceiptTotalsZero() {
    let draft = Self.manualDraft()

    XCTAssertEqual(draft.subtotal, 0)
    XCTAssertEqual(draft.total, 0)
  }

  // MARK: Entering amounts

  func testTypingATotalEntersIt() {
    let draft = Self.manualDraft(items: [10])

    draft.setTotal(12)

    XCTAssertFalse(draft.isTotalCalculated)
    XCTAssertEqual(draft.total, 12)
  }

  func testAnEnteredTotalStaysWhenItemsAreAdded() {
    let draft = Self.manualDraft()
    draft.setTotal(55)

    _ = draft.addItem(lineTotal: 10)

    XCTAssertEqual(draft.total, 55)
  }

  func testAnEnteredTotalTheItemsDontReachIsFlagged() {
    let draft = Self.manualDraft()
    draft.setTotal(55)

    _ = draft.addItem(lineTotal: 10)

    XCTAssertEqual(ReceiptBalanceNotice.notice(for: draft)?.kind, .total)
  }

  func testItemsReachingAnEnteredTotalClearTheNotice() {
    let draft = Self.manualDraft()
    draft.setTotal(55)

    _ = draft.addItem(lineTotal: 50)
    draft.addAdjustment(.tax, amount: 5)

    XCTAssertEqual(draft.total, 55)
    XCTAssertNil(ReceiptBalanceNotice.notice(for: draft))
  }

  func testAnEnteredTotalThatAddsUpStaysWhenAnItemIsAdded() {
    let draft = Self.manualDraft(items: [10])
    draft.setTotal(10)

    _ = draft.addItem(lineTotal: 5)

    XCTAssertEqual(draft.total, 10)
  }

  func testAnEnteredTotalThatAddsUpFollowsATip() {
    let draft = Self.manualDraft(items: [10])
    draft.setTotal(10)

    draft.addAdjustment(.tip, amount: 2)

    XCTAssertEqual(draft.total, 12)
  }

  func testAnEnteredTotalThatDoesntAddUpStaysForATip() {
    let draft = Self.manualDraft(items: [10])
    draft.setTotal(15)

    draft.addAdjustment(.tip, amount: 2)

    XCTAssertEqual(draft.total, 15)
  }

  func testAnEnteredSubtotalStaysWhenItemsChange() {
    let draft = Self.manualDraft(items: [10])
    draft.setSubtotal(12)

    _ = draft.addItem(lineTotal: 5)

    XCTAssertEqual(draft.subtotal, 12)
  }

  func testAnEnteredSubtotalTheItemsDontReachIsFlagged() {
    let draft = Self.manualDraft(items: [10])

    draft.setSubtotal(12)

    let notice = ReceiptBalanceNotice.notice(for: draft)
    XCTAssertEqual(notice?.kind, .items)
    XCTAssertEqual(notice?.actions, [.addItem(2), .setSubtotal(10)])
  }

  func testACalculatedTotalFollowsAnEnteredSubtotal() {
    let draft = Self.manualDraft(items: [10])

    draft.setSubtotal(12)
    draft.addAdjustment(.tax, amount: 1)

    XCTAssertEqual(draft.total, 13)
  }

  func testClearingTheTotalCalculatesItAgain() {
    let draft = Self.manualDraft(items: [10])
    draft.setTotal(55)

    draft.setTotal(nil)

    XCTAssertTrue(draft.isTotalCalculated)
    XCTAssertEqual(draft.total, 10)
  }

  func testClearingTheSubtotalCalculatesItAgain() {
    let draft = Self.manualDraft(items: [10])
    draft.setSubtotal(12)

    draft.setSubtotal(nil)

    XCTAssertTrue(draft.isSubtotalCalculated)
    XCTAssertEqual(draft.subtotal, 10)
  }

  func testAZeroTotalIsCalculated() {
    let draft = Self.manualDraft(items: [10])
    draft.setTotal(55)

    draft.setTotal(0)

    XCTAssertTrue(draft.isTotalCalculated)
    XCTAssertEqual(draft.total, 10)
  }

  // MARK: Typing

  func testTypingTheTotalDownToZeroKeepsTheZeroWhileTyping() {
    let draft = Self.manualDraft(items: [10])
    draft.beginEditing(.total)

    draft.setTotal(0)

    XCTAssertEqual(draft.enteredTotal, 0)
  }

  func testATotalTypedDownToZeroIsCalculatedWhenTypingEnds() {
    let draft = Self.manualDraft(items: [10])
    draft.beginEditing(.total)
    draft.setTotal(0)

    draft.endEditing()

    XCTAssertNil(draft.enteredTotal)
    XCTAssertEqual(draft.total, 10)
  }

  func testATotalTypedDownToZeroIsCalculatedWhenAnotherFieldIsTyped() {
    let draft = Self.manualDraft(items: [10])
    draft.beginEditing(.total)
    draft.setTotal(0)

    draft.beginEditing(.subtotal)

    XCTAssertNil(draft.enteredTotal)
  }

  func testASubtotalTypedDownToZeroIsCalculatedWhenTypingEnds() {
    let draft = Self.manualDraft(items: [10])
    draft.beginEditing(.subtotal)
    draft.setSubtotal(0)

    draft.endEditing()

    XCTAssertNil(draft.enteredSubtotal)
    XCTAssertEqual(draft.subtotal, 10)
  }

  func testTypingOverACalculatedTotalEntersWhatWasTyped() {
    let draft = Self.manualDraft(items: [10])
    draft.beginEditing(.total)

    draft.setTotal(0.01)
    draft.setTotal(0.12)
    draft.setTotal(1.25)
    draft.endEditing()

    XCTAssertEqual(draft.total, 1.25)
    XCTAssertFalse(draft.isTotalCalculated)
  }

  func testTypingAnEnteredSubtotalMovesACalculatedTotal() {
    let draft = Self.manualDraft(items: [10])
    draft.addAdjustment(.tax, amount: 1)
    draft.beginEditing(.subtotal)

    draft.setSubtotal(0.02)
    draft.setSubtotal(0.20)
    draft.setSubtotal(2)

    XCTAssertEqual(draft.total, 3)
  }

  // MARK: Read receipts

  func testReadReceiptKeepsItsPrintedAmounts() {
    let draft = ReceiptDraft.fixture()

    XCTAssertFalse(draft.isSubtotalCalculated)
    XCTAssertFalse(draft.isTotalCalculated)
  }

  func testAmountsTheReadDidntFindAreCalculated() {
    let draft = ReceiptDraft.fixture(subtotal: 0, total: 0)

    XCTAssertTrue(draft.isSubtotalCalculated)
    XCTAssertTrue(draft.isTotalCalculated)
    XCTAssertEqual(draft.total, 30)
  }

  func testAddingAMissingItemReachesThePrintedSubtotal() {
    let draft = ReceiptDraft.fixture(subtotal: 33)

    _ = draft.addItem(lineTotal: 3)

    XCTAssertEqual(draft.subtotal, 33)
    XCTAssertEqual(draft.total, 33)
    XCTAssertTrue(draft.balance.isBalanced)
  }

  func testRemovingAnItemKeepsThePrintedSubtotal() {
    let draft = ReceiptDraft.fixture()

    draft.removeItem(id: draft.items[0].id)

    XCTAssertEqual(draft.subtotal, 30)
  }

  func testRemovingAnItemKeepsThePrintedTotal() {
    let draft = ReceiptDraft.fixture()

    draft.removeItem(id: draft.items[0].id)

    XCTAssertEqual(draft.total, 30)
  }

  func testRemovingAnItemFromAReceiptThatAddedUpIsFlagged() {
    let draft = ReceiptDraft.fixture()

    draft.removeItem(id: draft.items[0].id)

    XCTAssertEqual(ReceiptBalanceNotice.notice(for: draft)?.kind, .items)
  }

  func testChangingAPriceOnAReceiptThatAddedUpIsFlagged() {
    let draft = ReceiptDraft.fixture()

    draft.items[0].lineTotal = 11

    XCTAssertEqual(draft.total, 30)
    XCTAssertEqual(ReceiptBalanceNotice.notice(for: draft)?.kind, .items)
  }

  func testATipLeftAfterPrintingRaisesThePrintedTotal() {
    let draft = ReceiptDraft.fixture(tax: 2)

    draft.setTipPercentage(20)

    XCTAssertEqual(draft.total, 38)
    XCTAssertFalse(draft.isTotalCalculated)
  }

  func testAReceiptWithoutATotalFollowsItsItems() {
    let draft = ReceiptDraft.fixture(total: 0)

    draft.removeItem(id: draft.items[0].id)

    XCTAssertEqual(draft.total, 30)
  }

  func testAReceiptWithoutASubtotalOrTotalFollowsItsItems() {
    let draft = ReceiptDraft.fixture(subtotal: 0, tax: 2, total: 0)

    draft.removeItem(id: draft.items[0].id)

    XCTAssertEqual(draft.subtotal, 20)
    XCTAssertEqual(draft.total, 22)
  }

  func testAReceiptWithoutASubtotalChecksItsItemsAgainstThePrintedTotal() {
    let draft = ReceiptDraft.fixture(subtotal: 0, total: 30)

    _ = draft.addItem(lineTotal: 5)

    XCTAssertEqual(draft.subtotal, 35)
    XCTAssertEqual(draft.total, 30)
    XCTAssertEqual(ReceiptBalanceNotice.notice(for: draft)?.kind, .total)
  }

  func testConfirmingTaxFillsAPrintedTotalThatLackedIt() {
    let draft = ReceiptDraft.fixture(total: 32.40)

    draft.confirm(.tax, amount: 2.40)

    XCTAssertEqual(draft.total, 32.40)
    XCTAssertTrue(draft.balance.isBalanced)
  }

  func testConfirmingTaxRaisesATotalTheReadDidntFind() {
    let draft = ReceiptDraft.fixture(total: 0)

    draft.confirm(.tax, amount: 2.40)

    XCTAssertEqual(draft.total, 32.40)
  }

  // MARK: Notice fixes

  func testSettingTheSubtotalToTheItemsCalculatesIt() throws {
    let draft = ReceiptDraft.fixture(subtotal: 33)
    let action = try XCTUnwrap(ReceiptBalanceNotice.notice(for: draft)?.actions.last)

    draft.fix(with: action)

    XCTAssertTrue(draft.isSubtotalCalculated)
    XCTAssertEqual(draft.subtotal, 30)
  }

  func testASubtotalSetToTheItemsFollowsThem() throws {
    let draft = ReceiptDraft.fixture(subtotal: 33, total: 0)
    let action = try XCTUnwrap(ReceiptBalanceNotice.notice(for: draft)?.actions.last)
    draft.fix(with: action)

    _ = draft.addItem(lineTotal: 5)

    XCTAssertEqual(draft.subtotal, 35)
    XCTAssertEqual(draft.total, 35)
  }

  func testSettingTheTotalCalculatesIt() throws {
    let draft = ReceiptDraft.fixture(total: 35)
    let action = try XCTUnwrap(ReceiptBalanceNotice.notice(for: draft)?.actions.first)

    draft.fix(with: action)

    XCTAssertTrue(draft.isTotalCalculated)
    XCTAssertEqual(draft.total, 30)
  }

  func testATotalSetToItsPartsFollowsThem() throws {
    let draft = ReceiptDraft.fixture(subtotal: 0, total: 35)
    let action = try XCTUnwrap(ReceiptBalanceNotice.notice(for: draft)?.actions.first)
    draft.fix(with: action)

    _ = draft.addItem(lineTotal: 5)

    XCTAssertEqual(draft.total, 35)
  }

  func testAddingAnItemFromANoticeChangesNothingYet() throws {
    let draft = ReceiptDraft.fixture(subtotal: 33)

    draft.fix(with: .addItem(3))

    XCTAssertEqual(draft.items.count, 2)
    XCTAssertFalse(draft.isSubtotalCalculated)
  }

  func testSettingTheSubtotalKeepsAnAmountCalculatingWouldntGive() {
    let draft = ReceiptDraft.fixture(subtotal: 40, total: 0)

    draft.fix(with: .setSubtotal(31))

    XCTAssertFalse(draft.isSubtotalCalculated)
    XCTAssertEqual(draft.subtotal, 31)
  }

  // MARK: Saving

  func testCalculatedAmountsAreSavedAsCalculated() throws {
    let draft = Self.manualDraft(items: [10])

    let amounts = try XCTUnwrap(Self.saved(draft).receipt?.amounts)

    XCTAssertEqual(amounts.calculated, [.subtotal, .total])
  }

  func testACalculatedTotalIsSavedAsTheAmountShown() throws {
    let draft = Self.manualDraft(items: [10])
    draft.addAdjustment(.tax, amount: 1)

    let amounts = try XCTUnwrap(Self.saved(draft).receipt?.amounts)

    XCTAssertEqual(amounts.subtotal.value, "10")
    XCTAssertEqual(amounts.total.value, "11")
  }

  func testEnteredAmountsAreSavedWithoutCalculated() throws {
    let draft = ReceiptDraft.fixture()

    let amounts = try XCTUnwrap(Self.saved(draft).receipt?.amounts)

    XCTAssertNil(amounts.calculated)
  }

  func testACalculatedTotalStillFollowsAfterLoading() throws {
    let draft = Self.manualDraft(items: [10])

    let loaded = try ReceiptDraft(document: Self.saved(draft))
    _ = loaded.addItem(lineTotal: 5)

    XCTAssertTrue(loaded.isTotalCalculated)
    XCTAssertEqual(loaded.total, 15)
  }

  func testAnEnteredTotalStaysEnteredAfterLoading() throws {
    let draft = Self.manualDraft(items: [10])
    draft.setTotal(12)

    let loaded = try ReceiptDraft(document: Self.saved(draft))

    XCTAssertFalse(loaded.isTotalCalculated)
    XCTAssertEqual(loaded.total, 12)
  }

  func testAnEnteredTotalThatMatchesItsPartsStaysEnteredAfterLoading() throws {
    let draft = Self.manualDraft(items: [10])
    draft.setTotal(10)

    let loaded = try ReceiptDraft(document: Self.saved(draft))

    XCTAssertFalse(loaded.isTotalCalculated)
  }

  func testAnOlderReceiptsZeroTotalIsCalculated() throws {
    var document = try Self.saved(Self.manualDraft(items: [10]))
    document.receipt?.amounts.calculated = nil
    document.receipt?.amounts.total = DecimalString(Money.zero)

    let loaded = try ReceiptDraft(document: document)

    XCTAssertTrue(loaded.isTotalCalculated)
    XCTAssertEqual(loaded.total, 10)
  }

  func testAnOlderReceiptsPrintedTotalStaysEntered() throws {
    var document = try Self.saved(ReceiptDraft.fixture(total: 35))
    document.receipt?.amounts.calculated = nil

    let loaded = try ReceiptDraft(document: document)

    XCTAssertFalse(loaded.isTotalCalculated)
    XCTAssertEqual(loaded.total, 35)
  }

  func testTheLibraryShowsAnOlderReceiptsCalculatedTotal() throws {
    var document = try Self.saved(Self.manualDraft(items: [10]))
    document.receipt?.amounts.calculated = nil
    document.receipt?.amounts.total = DecimalString(Money.zero)

    XCTAssertEqual(try ReceiptSummary(document).total, 10)
  }

  func testTheLibraryShowsAnEnteredTotal() throws {
    let document = try Self.saved(ReceiptDraft.fixture(total: 35))

    XCTAssertEqual(try ReceiptSummary(document).total, 35)
  }

  // MARK: Helpers

  /// A receipt being entered by hand, with an item for each of `items`.
  private static func manualDraft(items: [Money] = []) -> ReceiptDraft {
    let draft = ReceiptDraft(receipt: ParsedReceipt(currency: "USD"), backgroundStyle: .mint)
    for lineTotal in items {
      let id = draft.addItem(lineTotal: lineTotal)
      if let index = draft.items.firstIndex(where: { $0.id == id }) {
        draft.items[index].description = "Item"
      }
    }
    return draft
  }

  private static func saved(_ draft: ReceiptDraft) throws -> ReceiptDocument {
    ReceiptDocument.pending(id: draft.id).updating(from: draft)
  }
}
