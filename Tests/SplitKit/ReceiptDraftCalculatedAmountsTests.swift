import ReceiptKit
import Testing

@testable import SplitKit

/// A subtotal or total is either calculated from what it's made of, or entered: printed on the
/// receipt or typed in. Calculated amounts follow every change; entered ones only move with a tax,
/// tip, or savings change while they add up, and never with the items.
struct ReceiptDraftCalculatedAmountsTests {
  // MARK: Manual receipts

  @Test func manualReceiptStartsWithCalculatedAmounts() {
    let draft = Self.manualDraft()

    #expect(draft.isSubtotalCalculated)
    #expect(draft.isTotalCalculated)
  }

  @Test func addingAnItemRaisesTheSubtotalAndTotal() {
    var draft = Self.manualDraft()

    _ = draft.addItem(lineTotal: 10)

    #expect(draft.subtotal == 10)
    #expect(draft.total == 10)
  }

  @Test func editingAnItemsPriceMovesTheTotal() {
    var draft = Self.manualDraft(items: [10, 5])

    draft.items[0].lineTotal = 12

    #expect(draft.subtotal == 17)
    #expect(draft.total == 17)
  }

  @Test func removingAnItemLowersTheTotal() {
    var draft = Self.manualDraft(items: [10, 5])

    draft.removeItem(id: draft.items[1].id)

    #expect(draft.total == 10)
  }

  @Test func splittingAnItemKeepsTheTotal() {
    var draft = Self.manualDraft(items: [10])

    draft.splitItem(id: draft.items[0].id, into: 3)

    #expect(draft.total == 10)
  }

  @Test func aNegativeItemLowersTheTotal() {
    var draft = Self.manualDraft(items: [10])

    _ = draft.addItem(lineTotal: -2)

    #expect(draft.total == 8)
  }

  @Test func taxAddsToACalculatedTotal() {
    var draft = Self.manualDraft(items: [10])

    draft.addAdjustment(.tax, amount: 0.80)

    #expect(draft.total == 10.80)
    #expect(draft.isTotalCalculated)
  }

  @Test func savingsComeOffTheTotal() {
    var draft = Self.manualDraft(items: [10])

    draft.addAdjustment(.savings, amount: 2)

    #expect(draft.total == 8)
  }

  @Test func removingTaxLowersTheTotal() {
    var draft = Self.manualDraft(items: [10])
    draft.addAdjustment(.tax, amount: 0.80)

    draft.removeAdjustment(.tax)

    #expect(draft.total == 10)
  }

  @Test func itemsAddedAfterTaxRaiseTheTotal() {
    var draft = Self.manualDraft(items: [10])
    draft.addAdjustment(.tax, amount: 0.80)

    _ = draft.addItem(lineTotal: 5)

    #expect(draft.total == 15.80)
  }

  @Test func tipPercentageFollowsNewItemsIntoTheTotal() {
    var draft = Self.manualDraft(items: [10])
    draft.setTipPercentage(20)

    _ = draft.addItem(lineTotal: 10)

    #expect(draft.tip == 4)
    #expect(draft.total == 24)
  }

  @Test func manualReceiptAddsUpAfterEveryChange() {
    var draft = Self.manualDraft(items: [10, 5])
    draft.addAdjustment(.tax, amount: 1.20)
    draft.setTipPercentage(18)
    draft.items[1].lineTotal = 7
    draft.removeItem(id: draft.items[0].id)

    #expect(draft.balance.isBalanced)
    #expect(ReceiptBalanceNotice.notice(for: draft) == nil)
  }

  // MARK: Entering amounts

  @Test func typingATotalEntersIt() {
    var draft = Self.manualDraft(items: [10])

    draft.setTotal(12)

    #expect(!draft.isTotalCalculated)
    #expect(draft.total == 12)
  }

  @Test func anEnteredTotalTheItemsDontReachStaysAndIsFlagged() {
    var draft = Self.manualDraft()
    draft.setTotal(55)

    _ = draft.addItem(lineTotal: 10)

    #expect(draft.total == 55)
    #expect(ReceiptBalanceNotice.notice(for: draft)?.kind == .total)
  }

  @Test func itemsReachingAnEnteredTotalClearTheNotice() {
    var draft = Self.manualDraft()
    draft.setTotal(55)

    _ = draft.addItem(lineTotal: 50)
    draft.addAdjustment(.tax, amount: 5)

    #expect(draft.total == 55)
    #expect(ReceiptBalanceNotice.notice(for: draft) == nil)
  }

  @Test func anEnteredTotalThatAddsUpStaysWhenAnItemIsAdded() {
    var draft = Self.manualDraft(items: [10])
    draft.setTotal(10)

    _ = draft.addItem(lineTotal: 5)

    #expect(draft.total == 10)
  }

  @Test func anEnteredSubtotalStaysWhenItemsChange() {
    var draft = Self.manualDraft(items: [10])
    draft.setSubtotal(12)

    _ = draft.addItem(lineTotal: 5)

    #expect(draft.subtotal == 12)
  }

  @Test func anEnteredSubtotalTheItemsDontReachIsFlagged() {
    var draft = Self.manualDraft(items: [10])

    draft.setSubtotal(12)

    let notice = ReceiptBalanceNotice.notice(for: draft)
    #expect(notice?.kind == .items)
    #expect(notice?.actions == [.addItem(2), .setSubtotal(10)])
  }

  @Test func aCalculatedTotalFollowsAnEnteredSubtotal() {
    var draft = Self.manualDraft(items: [10])

    draft.setSubtotal(12)
    draft.addAdjustment(.tax, amount: 1)

    #expect(draft.total == 13)
  }

  @Test func clearingTheTotalCalculatesItAgain() {
    var draft = Self.manualDraft(items: [10])
    draft.setTotal(55)

    draft.setTotal(nil)

    #expect(draft.isTotalCalculated)
    #expect(draft.total == 10)
  }

  @Test func clearingTheSubtotalCalculatesItAgain() {
    var draft = Self.manualDraft(items: [10])
    draft.setSubtotal(12)

    draft.setSubtotal(nil)

    #expect(draft.isSubtotalCalculated)
    #expect(draft.subtotal == 10)
  }

  // MARK: Typing

  @Test func typingTheTotalDownToZeroKeepsTheZeroWhileTyping() {
    var draft = Self.manualDraft(items: [10])
    draft.beginEditing(.total)

    draft.setTotal(0)

    #expect(draft.enteredTotal == 0)
  }

  @Test func aTotalTypedDownToZeroIsCalculatedWhenTypingEnds() {
    var draft = Self.manualDraft(items: [10])
    draft.beginEditing(.total)
    draft.setTotal(0)

    draft.endEditing()

    #expect(draft.enteredTotal == nil)
    #expect(draft.total == 10)
  }

  @Test func aTotalTypedDownToZeroIsCalculatedWhenAnotherFieldIsTyped() {
    var draft = Self.manualDraft(items: [10])
    draft.beginEditing(.total)
    draft.setTotal(0)

    draft.beginEditing(.subtotal)

    #expect(draft.enteredTotal == nil)
  }

  @Test func aSubtotalTypedDownToZeroIsCalculatedWhenTypingEnds() {
    var draft = Self.manualDraft(items: [10])
    draft.beginEditing(.subtotal)
    draft.setSubtotal(0)

    draft.endEditing()

    #expect(draft.enteredSubtotal == nil)
    #expect(draft.subtotal == 10)
  }

  @Test func typingOverACalculatedTotalEntersWhatWasTyped() {
    var draft = Self.manualDraft(items: [10])
    draft.beginEditing(.total)

    draft.setTotal(0.01)
    draft.setTotal(0.12)
    draft.setTotal(1.25)
    draft.endEditing()

    #expect(draft.total == 1.25)
    #expect(!draft.isTotalCalculated)
  }

  @Test func typingAnEnteredSubtotalMovesACalculatedTotal() {
    var draft = Self.manualDraft(items: [10])
    draft.addAdjustment(.tax, amount: 1)
    draft.beginEditing(.subtotal)

    draft.setSubtotal(0.02)
    draft.setSubtotal(0.20)
    draft.setSubtotal(2)

    #expect(draft.total == 3)
  }

  // MARK: Read receipts

  @Test func readReceiptKeepsItsPrintedAmounts() {
    let draft = ReceiptDraft.fixture()

    #expect(!draft.isSubtotalCalculated)
    #expect(!draft.isTotalCalculated)
  }

  @Test func amountsTheReadDidntFindAreCalculated() {
    let draft = ReceiptDraft.fixture(subtotal: 0, total: 0)

    #expect(draft.isSubtotalCalculated)
    #expect(draft.isTotalCalculated)
    #expect(draft.total == 30)
  }

  @Test func addingAMissingItemReachesThePrintedSubtotal() {
    var draft = ReceiptDraft.fixture(subtotal: 33)

    _ = draft.addItem(lineTotal: 3)

    #expect(draft.subtotal == 33)
    #expect(draft.total == 33)
    #expect(draft.balance.isBalanced)
  }

  @Test func removingAnItemKeepsThePrintedSubtotal() {
    var draft = ReceiptDraft.fixture()

    draft.removeItem(id: draft.items[0].id)

    #expect(draft.subtotal == 30)
  }

  @Test func removingAnItemKeepsThePrintedTotalAndIsFlagged() {
    var draft = ReceiptDraft.fixture()

    draft.removeItem(id: draft.items[0].id)

    #expect(draft.total == 30)
    #expect(ReceiptBalanceNotice.notice(for: draft)?.kind == .items)
  }

  @Test func changingAPriceOnAReceiptThatAddedUpIsFlagged() {
    var draft = ReceiptDraft.fixture()

    draft.items[0].lineTotal = 11

    #expect(draft.total == 30)
    #expect(ReceiptBalanceNotice.notice(for: draft)?.kind == .items)
  }

  @Test func aTipLeftAfterPrintingRaisesThePrintedTotal() {
    var draft = ReceiptDraft.fixture(tax: 2)

    draft.setTipPercentage(20)

    #expect(draft.total == 38)
    #expect(!draft.isTotalCalculated)
  }

  @Test func aReceiptWithoutASubtotalChecksItsItemsAgainstThePrintedTotal() {
    var draft = ReceiptDraft.fixture(subtotal: 0, total: 30)

    _ = draft.addItem(lineTotal: 5)

    #expect(draft.subtotal == 35)
    #expect(draft.total == 30)
    #expect(ReceiptBalanceNotice.notice(for: draft)?.kind == .total)
  }

  @Test func confirmingTaxFillsAPrintedTotalThatLackedIt() {
    var draft = ReceiptDraft.fixture(total: 32.40)

    draft.confirm(.tax, amount: 2.40)

    #expect(draft.total == 32.40)
    #expect(draft.balance.isBalanced)
  }

  @Test func confirmingTaxRaisesATotalTheReadDidntFind() {
    var draft = ReceiptDraft.fixture(total: 0)

    draft.confirm(.tax, amount: 2.40)

    #expect(draft.total == 32.40)
  }

  // MARK: Notice fixes

  @Test func settingTheSubtotalToTheItemsCalculatesIt() throws {
    var draft = ReceiptDraft.fixture(subtotal: 33)
    let action = try #require(ReceiptBalanceNotice.notice(for: draft)?.actions.last)

    draft.fix(with: action)

    #expect(draft.isSubtotalCalculated)
    #expect(draft.subtotal == 30)
  }

  @Test func aSubtotalSetToTheItemsFollowsThem() throws {
    var draft = ReceiptDraft.fixture(subtotal: 33, total: 0)
    let action = try #require(ReceiptBalanceNotice.notice(for: draft)?.actions.last)
    draft.fix(with: action)

    _ = draft.addItem(lineTotal: 5)

    #expect(draft.subtotal == 35)
    #expect(draft.total == 35)
  }

  @Test func settingTheTotalCalculatesIt() throws {
    var draft = ReceiptDraft.fixture(total: 35)
    let action = try #require(ReceiptBalanceNotice.notice(for: draft)?.actions.first)

    draft.fix(with: action)

    #expect(draft.isTotalCalculated)
    #expect(draft.total == 30)
  }

  @Test func aTotalSetToItsPartsFollowsThem() throws {
    var draft = ReceiptDraft.fixture(subtotal: 0, total: 35)
    let action = try #require(ReceiptBalanceNotice.notice(for: draft)?.actions.first)
    draft.fix(with: action)

    _ = draft.addItem(lineTotal: 5)

    #expect(draft.total == 35)
  }

  @Test func addingAnItemFromANoticeChangesNothingYet() throws {
    var draft = ReceiptDraft.fixture(subtotal: 33)

    draft.fix(with: .addItem(3))

    #expect(draft.items.count == 2)
    #expect(!draft.isSubtotalCalculated)
  }

  @Test func settingTheSubtotalToTheItemsLeavesAnEnteredTotal() throws {
    var draft = ReceiptDraft.fixture(subtotal: 25, tax: 2, total: 27)
    let action = try #require(ReceiptBalanceNotice.notice(for: draft)?.actions.last)

    draft.fix(with: action)

    #expect(draft.subtotal == 30)
    #expect(draft.total == 27)
    #expect(ReceiptBalanceNotice.notice(for: draft)?.kind == .total)
  }

  @Test func settingTheSubtotalKeepsAnAmountCalculatingWouldntGive() {
    var draft = ReceiptDraft.fixture(subtotal: 40, total: 0)

    draft.fix(with: .setSubtotal(31))

    #expect(!draft.isSubtotalCalculated)
    #expect(draft.subtotal == 31)
  }

  // MARK: Saving

  @Test func calculatedAmountsAreSavedAsCalculated() throws {
    let draft = Self.manualDraft(items: [10])

    let amounts = try #require(Self.saved(draft).receipt?.amounts)

    #expect(amounts.calculated == [.subtotal, .total])
  }

  @Test func aCalculatedTotalIsSavedAsTheAmountShown() throws {
    var draft = Self.manualDraft(items: [10])
    draft.addAdjustment(.tax, amount: 1)

    let amounts = try #require(Self.saved(draft).receipt?.amounts)

    #expect(amounts.subtotal.value == "10")
    #expect(amounts.total.value == "11")
  }

  @Test func enteredAmountsAreSavedWithoutCalculated() throws {
    let draft = ReceiptDraft.fixture()

    let amounts = try #require(Self.saved(draft).receipt?.amounts)

    #expect(amounts.calculated == nil)
  }

  @Test func aCalculatedTotalStillFollowsAfterLoading() throws {
    let draft = Self.manualDraft(items: [10])

    var loaded = try ReceiptDraft(document: Self.saved(draft))
    _ = loaded.addItem(lineTotal: 5)

    #expect(loaded.isTotalCalculated)
    #expect(loaded.total == 15)
  }

  @Test func anEnteredTotalStaysEnteredAfterLoading() throws {
    var draft = Self.manualDraft(items: [10])
    draft.setTotal(12)

    let loaded = try ReceiptDraft(document: Self.saved(draft))

    #expect(!loaded.isTotalCalculated)
    #expect(loaded.total == 12)
  }

  @Test func anEnteredTotalThatMatchesItsPartsStaysEnteredAfterLoading() throws {
    var draft = Self.manualDraft(items: [10])
    draft.setTotal(10)

    let loaded = try ReceiptDraft(document: Self.saved(draft))

    #expect(!loaded.isTotalCalculated)
  }

  @Test func anOlderReceiptsZeroTotalIsCalculated() throws {
    var document = try Self.saved(Self.manualDraft(items: [10]))
    document.receipt?.amounts.calculated = nil
    document.receipt?.amounts.total = DecimalString(Money.zero)

    let loaded = try ReceiptDraft(document: document)

    #expect(loaded.isTotalCalculated)
    #expect(loaded.total == 10)
  }

  @Test func anOlderReceiptsPrintedTotalStaysEntered() throws {
    var document = try Self.saved(ReceiptDraft.fixture(total: 35))
    document.receipt?.amounts.calculated = nil

    let loaded = try ReceiptDraft(document: document)

    #expect(!loaded.isTotalCalculated)
    #expect(loaded.total == 35)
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
