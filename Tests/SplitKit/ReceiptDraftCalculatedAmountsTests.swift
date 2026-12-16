import ReceiptKit
import XCTest

@testable import SplitKit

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

  func testAddingAnItemRaisesTheSubtotalAndTotal() {
    var draft = Self.manualDraft()

    _ = draft.addItem(lineTotal: 10)

    XCTAssertEqual(draft.subtotal, 10)
    XCTAssertEqual(draft.total, 10)
  }

  func testEditingAnItemsPriceMovesTheTotal() {
    var draft = Self.manualDraft(items: [10, 5])

    draft.items[0].lineTotal = 12

    XCTAssertEqual(draft.subtotal, 17)
    XCTAssertEqual(draft.total, 17)
  }

  func testRemovingAnItemLowersTheTotal() {
    var draft = Self.manualDraft(items: [10, 5])

    draft.removeItem(id: draft.items[1].id)

    XCTAssertEqual(draft.total, 10)
  }

  func testSplittingAnItemKeepsTheTotal() {
    var draft = Self.manualDraft(items: [10])

    draft.splitItem(id: draft.items[0].id, into: 3)

    XCTAssertEqual(draft.total, 10)
  }

  func testANegativeItemLowersTheTotal() {
    var draft = Self.manualDraft(items: [10])

    _ = draft.addItem(lineTotal: -2)

    XCTAssertEqual(draft.total, 8)
  }

  func testTaxAddsToACalculatedTotal() {
    var draft = Self.manualDraft(items: [10])

    draft.addAdjustment(.tax, amount: 0.80)

    XCTAssertEqual(draft.total, 10.80)
    XCTAssertTrue(draft.isTotalCalculated)
  }

  func testSavingsComeOffTheTotal() {
    var draft = Self.manualDraft(items: [10])

    draft.addAdjustment(.savings, amount: 2)

    XCTAssertEqual(draft.total, 8)
  }

  func testRemovingTaxLowersTheTotal() {
    var draft = Self.manualDraft(items: [10])
    draft.addAdjustment(.tax, amount: 0.80)

    draft.removeAdjustment(.tax)

    XCTAssertEqual(draft.total, 10)
  }

  func testItemsAddedAfterTaxRaiseTheTotal() {
    var draft = Self.manualDraft(items: [10])
    draft.addAdjustment(.tax, amount: 0.80)

    _ = draft.addItem(lineTotal: 5)

    XCTAssertEqual(draft.total, 15.80)
  }

  func testTipPercentageFollowsNewItemsIntoTheTotal() {
    var draft = Self.manualDraft(items: [10])
    draft.setTipPercentage(20)

    _ = draft.addItem(lineTotal: 10)

    XCTAssertEqual(draft.tip, 4)
    XCTAssertEqual(draft.total, 24)
  }

  func testManualReceiptAddsUpAfterEveryChange() {
    var draft = Self.manualDraft(items: [10, 5])
    draft.addAdjustment(.tax, amount: 1.20)
    draft.setTipPercentage(18)
    draft.items[1].lineTotal = 7
    draft.removeItem(id: draft.items[0].id)

    XCTAssertTrue(draft.balance.isBalanced)
    XCTAssertNil(ReceiptBalanceNotice.notice(for: draft))
  }

  // MARK: Entering amounts

  func testTypingATotalEntersIt() {
    var draft = Self.manualDraft(items: [10])

    draft.setTotal(12)

    XCTAssertFalse(draft.isTotalCalculated)
    XCTAssertEqual(draft.total, 12)
  }

  func testAnEnteredTotalTheItemsDontReachStaysAndIsFlagged() {
    var draft = Self.manualDraft()
    draft.setTotal(55)

    _ = draft.addItem(lineTotal: 10)

    XCTAssertEqual(draft.total, 55)
    XCTAssertEqual(ReceiptBalanceNotice.notice(for: draft)?.kind, .total)
  }

  func testItemsReachingAnEnteredTotalClearTheNotice() {
    var draft = Self.manualDraft()
    draft.setTotal(55)

    _ = draft.addItem(lineTotal: 50)
    draft.addAdjustment(.tax, amount: 5)

    XCTAssertEqual(draft.total, 55)
    XCTAssertNil(ReceiptBalanceNotice.notice(for: draft))
  }

  func testAnEnteredTotalThatAddsUpStaysWhenAnItemIsAdded() {
    var draft = Self.manualDraft(items: [10])
    draft.setTotal(10)

    _ = draft.addItem(lineTotal: 5)

    XCTAssertEqual(draft.total, 10)
  }

  func testAnEnteredSubtotalStaysWhenItemsChange() {
    var draft = Self.manualDraft(items: [10])
    draft.setSubtotal(12)

    _ = draft.addItem(lineTotal: 5)

    XCTAssertEqual(draft.subtotal, 12)
  }

  func testAnEnteredSubtotalTheItemsDontReachIsFlagged() {
    var draft = Self.manualDraft(items: [10])

    draft.setSubtotal(12)

    let notice = ReceiptBalanceNotice.notice(for: draft)
    XCTAssertEqual(notice?.kind, .items)
    XCTAssertEqual(notice?.actions, [.addItem(2), .setSubtotal(10)])
  }

  func testACalculatedTotalFollowsAnEnteredSubtotal() {
    var draft = Self.manualDraft(items: [10])

    draft.setSubtotal(12)
    draft.addAdjustment(.tax, amount: 1)

    XCTAssertEqual(draft.total, 13)
  }

  func testClearingTheTotalCalculatesItAgain() {
    var draft = Self.manualDraft(items: [10])
    draft.setTotal(55)

    draft.setTotal(nil)

    XCTAssertTrue(draft.isTotalCalculated)
    XCTAssertEqual(draft.total, 10)
  }

  func testClearingTheSubtotalCalculatesItAgain() {
    var draft = Self.manualDraft(items: [10])
    draft.setSubtotal(12)

    draft.setSubtotal(nil)

    XCTAssertTrue(draft.isSubtotalCalculated)
    XCTAssertEqual(draft.subtotal, 10)
  }

  // MARK: Typing

  func testTypingTheTotalDownToZeroKeepsTheZeroWhileTyping() {
    var draft = Self.manualDraft(items: [10])
    draft.beginEditing(.total)

    draft.setTotal(0)

    XCTAssertEqual(draft.enteredTotal, 0)
  }

  func testATotalTypedDownToZeroIsCalculatedWhenTypingEnds() {
    var draft = Self.manualDraft(items: [10])
    draft.beginEditing(.total)
    draft.setTotal(0)

    draft.endEditing()

    XCTAssertNil(draft.enteredTotal)
    XCTAssertEqual(draft.total, 10)
  }

  func testATotalTypedDownToZeroIsCalculatedWhenAnotherFieldIsTyped() {
    var draft = Self.manualDraft(items: [10])
    draft.beginEditing(.total)
    draft.setTotal(0)

    draft.beginEditing(.subtotal)

    XCTAssertNil(draft.enteredTotal)
  }

  func testASubtotalTypedDownToZeroIsCalculatedWhenTypingEnds() {
    var draft = Self.manualDraft(items: [10])
    draft.beginEditing(.subtotal)
    draft.setSubtotal(0)

    draft.endEditing()

    XCTAssertNil(draft.enteredSubtotal)
    XCTAssertEqual(draft.subtotal, 10)
  }

  func testTypingOverACalculatedTotalEntersWhatWasTyped() {
    var draft = Self.manualDraft(items: [10])
    draft.beginEditing(.total)

    draft.setTotal(0.01)
    draft.setTotal(0.12)
    draft.setTotal(1.25)
    draft.endEditing()

    XCTAssertEqual(draft.total, 1.25)
    XCTAssertFalse(draft.isTotalCalculated)
  }

  func testTypingAnEnteredSubtotalMovesACalculatedTotal() {
    var draft = Self.manualDraft(items: [10])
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
    var draft = ReceiptDraft.fixture(subtotal: 33)

    _ = draft.addItem(lineTotal: 3)

    XCTAssertEqual(draft.subtotal, 33)
    XCTAssertEqual(draft.total, 33)
    XCTAssertTrue(draft.balance.isBalanced)
  }

  func testRemovingAnItemKeepsThePrintedSubtotal() {
    var draft = ReceiptDraft.fixture()

    draft.removeItem(id: draft.items[0].id)

    XCTAssertEqual(draft.subtotal, 30)
  }

  func testRemovingAnItemKeepsThePrintedTotalAndIsFlagged() {
    var draft = ReceiptDraft.fixture()

    draft.removeItem(id: draft.items[0].id)

    XCTAssertEqual(draft.total, 30)
    XCTAssertEqual(ReceiptBalanceNotice.notice(for: draft)?.kind, .items)
  }

  func testChangingAPriceOnAReceiptThatAddedUpIsFlagged() {
    var draft = ReceiptDraft.fixture()

    draft.items[0].lineTotal = 11

    XCTAssertEqual(draft.total, 30)
    XCTAssertEqual(ReceiptBalanceNotice.notice(for: draft)?.kind, .items)
  }

  func testATipLeftAfterPrintingRaisesThePrintedTotal() {
    var draft = ReceiptDraft.fixture(tax: 2)

    draft.setTipPercentage(20)

    XCTAssertEqual(draft.total, 38)
    XCTAssertFalse(draft.isTotalCalculated)
  }

  func testAReceiptWithoutASubtotalChecksItsItemsAgainstThePrintedTotal() {
    var draft = ReceiptDraft.fixture(subtotal: 0, total: 30)

    _ = draft.addItem(lineTotal: 5)

    XCTAssertEqual(draft.subtotal, 35)
    XCTAssertEqual(draft.total, 30)
    XCTAssertEqual(ReceiptBalanceNotice.notice(for: draft)?.kind, .total)
  }

  func testConfirmingTaxFillsAPrintedTotalThatLackedIt() {
    var draft = ReceiptDraft.fixture(total: 32.40)

    draft.confirm(.tax, amount: 2.40)

    XCTAssertEqual(draft.total, 32.40)
    XCTAssertTrue(draft.balance.isBalanced)
  }

  func testConfirmingTaxRaisesATotalTheReadDidntFind() {
    var draft = ReceiptDraft.fixture(total: 0)

    draft.confirm(.tax, amount: 2.40)

    XCTAssertEqual(draft.total, 32.40)
  }

  // MARK: Notice fixes

  func testSettingTheSubtotalToTheItemsCalculatesIt() throws {
    var draft = ReceiptDraft.fixture(subtotal: 33)
    let action = try XCTUnwrap(ReceiptBalanceNotice.notice(for: draft)?.actions.last)

    draft.fix(with: action)

    XCTAssertTrue(draft.isSubtotalCalculated)
    XCTAssertEqual(draft.subtotal, 30)
  }

  func testASubtotalSetToTheItemsFollowsThem() throws {
    var draft = ReceiptDraft.fixture(subtotal: 33, total: 0)
    let action = try XCTUnwrap(ReceiptBalanceNotice.notice(for: draft)?.actions.last)
    draft.fix(with: action)

    _ = draft.addItem(lineTotal: 5)

    XCTAssertEqual(draft.subtotal, 35)
    XCTAssertEqual(draft.total, 35)
  }

  func testSettingTheTotalCalculatesIt() throws {
    var draft = ReceiptDraft.fixture(total: 35)
    let action = try XCTUnwrap(ReceiptBalanceNotice.notice(for: draft)?.actions.first)

    draft.fix(with: action)

    XCTAssertTrue(draft.isTotalCalculated)
    XCTAssertEqual(draft.total, 30)
  }

  func testATotalSetToItsPartsFollowsThem() throws {
    var draft = ReceiptDraft.fixture(subtotal: 0, total: 35)
    let action = try XCTUnwrap(ReceiptBalanceNotice.notice(for: draft)?.actions.first)
    draft.fix(with: action)

    _ = draft.addItem(lineTotal: 5)

    XCTAssertEqual(draft.total, 35)
  }

  func testAddingAnItemFromANoticeChangesNothingYet() throws {
    var draft = ReceiptDraft.fixture(subtotal: 33)

    draft.fix(with: .addItem(3))

    XCTAssertEqual(draft.items.count, 2)
    XCTAssertFalse(draft.isSubtotalCalculated)
  }

  func testSettingTheSubtotalToTheItemsLeavesAnEnteredTotal() throws {
    var draft = ReceiptDraft.fixture(subtotal: 25, tax: 2, total: 27)
    let action = try XCTUnwrap(ReceiptBalanceNotice.notice(for: draft)?.actions.last)

    draft.fix(with: action)

    XCTAssertEqual(draft.subtotal, 30)
    XCTAssertEqual(draft.total, 27)
    XCTAssertEqual(ReceiptBalanceNotice.notice(for: draft)?.kind, .total)
  }

  func testSettingTheSubtotalKeepsAnAmountCalculatingWouldntGive() {
    var draft = ReceiptDraft.fixture(subtotal: 40, total: 0)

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
    var draft = Self.manualDraft(items: [10])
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

    var loaded = try ReceiptDraft(document: Self.saved(draft))
    _ = loaded.addItem(lineTotal: 5)

    XCTAssertTrue(loaded.isTotalCalculated)
    XCTAssertEqual(loaded.total, 15)
  }

  func testAnEnteredTotalStaysEnteredAfterLoading() throws {
    var draft = Self.manualDraft(items: [10])
    draft.setTotal(12)

    let loaded = try ReceiptDraft(document: Self.saved(draft))

    XCTAssertFalse(loaded.isTotalCalculated)
    XCTAssertEqual(loaded.total, 12)
  }

  func testAnEnteredTotalThatMatchesItsPartsStaysEnteredAfterLoading() throws {
    var draft = Self.manualDraft(items: [10])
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

  // MARK: Helpers

  /// A receipt being entered by hand, with an item for each of `items`.
  private static func manualDraft(items: [Money] = []) -> ReceiptDraft {
    var draft = ReceiptDraft(receipt: ParsedReceipt(currency: "USD"), backgroundStyle: .mint)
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
