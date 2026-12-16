import ReceiptKit
import Testing

@testable import SplitKit

struct ReceiptDraftBalanceTests {
  @Test func taxMovesTotalThatAddedUp() {
    var draft = ReceiptDraft.fixture()

    draft.tax = 2.50

    #expect(draft.total == 32.50)
  }

  @Test func balanceFollowsItemEditedInPlace() {
    var draft = ReceiptDraft.fixture()
    #expect(draft.balance.isBalanced)

    draft.items[0].lineTotal = 12

    #expect(draft.balance.itemsTotal == 32)
    #expect(!draft.balance.isBalanced)
  }

  @Test func taxLeavesTotalThatDidNotAddUp() {
    var draft = ReceiptDraft.fixture(total: 32.50)

    draft.tax = 2.50

    #expect(draft.total == 32.50)
    #expect(draft.balance.isBalanced)
  }

  @Test func changingTaxMovesTotalByTheChange() {
    var draft = ReceiptDraft.fixture(tax: 2.50)

    draft.tax = 3

    #expect(draft.total == 33)
  }

  @Test func addingTipMovesTotal() {
    var draft = ReceiptDraft.fixture()

    draft.addAdjustment(.tip, amount: 6)

    #expect(draft.total == 36)
  }

  @Test func removingTipMovesTotal() {
    var draft = ReceiptDraft.fixture()
    draft.addAdjustment(.tip, amount: 6)

    draft.removeAdjustment(.tip)

    #expect(draft.total == 30)
  }

  @Test func savingsLowerTotal() {
    var draft = ReceiptDraft.fixture()

    draft.savings = 5

    #expect(draft.total == 25)
  }

  @Test func savingsAlreadyInPricesKeepTheirPlacement() {
    var draft = ReceiptDraft.fixture(tax: 3, savings: 2, total: 33)

    draft.tax = 4

    #expect(draft.total == 34)
    #expect(!draft.balance.subtractsSavingsFromSubtotal)
  }

  @Test func subtotalMovesTotalThatAddedUp() {
    var draft = ReceiptDraft.fixture(tax: 3)

    draft.setSubtotal(40)

    #expect(draft.total == 43)
  }

  @Test func correctingMisreadSubtotalLeavesTotal() {
    var draft = ReceiptDraft.fixture(subtotal: 80, tax: 3, total: 33)

    draft.setSubtotal(30)

    #expect(draft.total == 33)
    #expect(draft.balance.isBalanced)
  }

  @Test func addedItemCarriesLineTotal() throws {
    var draft = ReceiptDraft.fixture()

    let id = draft.addItem(lineTotal: 5)

    #expect(try #require(draft.items.first { $0.id == id }).lineTotal == 5)
  }

  @Test func typingTipKeepsTotalThatDidNotAddUpWhenTypingBegan() {
    var draft = ReceiptDraft.fixture(tax: 3, total: 33.50)
    draft.addAdjustment(.tip)
    draft.beginEditing(.adjustment(.tip))

    for amount: Money in [0.05, 0.50, 5] { draft.tip = amount }

    #expect(draft.total == 33.50)
  }

  @Test func typingTaxKeepsTotalThatDidNotAddUpWhenTypingBegan() {
    var draft = ReceiptDraft.fixture(total: 30.50)
    draft.addAdjustment(.tax)
    draft.beginEditing(.adjustment(.tax))

    for amount: Money in [0.05, 0.50, 5] { draft.tax = amount }

    #expect(draft.total == 30.50)
  }

  @Test func typingSavingsKeepsTotalThatDidNotAddUpWhenTypingBegan() {
    var draft = ReceiptDraft.fixture(total: 29.50)
    draft.addAdjustment(.savings)
    draft.beginEditing(.adjustment(.savings))

    for amount: Money in [0.05, 0.50, 5] { draft.savings = amount }

    #expect(draft.total == 29.50)
  }

  @Test func typingSubtotalKeepsTotalThatDidNotAddUpWhenTypingBegan() {
    var draft = ReceiptDraft.fixture(subtotal: 35, tax: 3, total: 33.50)
    draft.beginEditing(.subtotal)

    for amount: Money in [3.05, 30.50, 305] { draft.setSubtotal(amount) }

    #expect(draft.total == 33.50)
  }

  @Test func typingTipMovesTotalThatAddedUpWhenTypingBegan() {
    var draft = ReceiptDraft.fixture(tax: 3)
    draft.addAdjustment(.tip)
    draft.beginEditing(.adjustment(.tip))

    for amount: Money in [0.05, 0.50, 5] { draft.tip = amount }

    #expect(draft.total == 38)
  }

  @Test func typingAgainJudgesTotalWhenTypingBeganAgain() {
    var draft = ReceiptDraft.fixture(tax: 3, total: 33.50)
    draft.addAdjustment(.tip)
    draft.beginEditing(.adjustment(.tip))
    draft.tip = 0.50
    draft.endEditing()

    draft.beginEditing(.adjustment(.tip))
    draft.tip = 5

    #expect(draft.total == 38)
  }

  @Test func typingIntoOneFieldLeavesOthersJudgedAsTheyAre() {
    var draft = ReceiptDraft.fixture(tax: 3)
    draft.addAdjustment(.tip)
    draft.beginEditing(.adjustment(.tax))

    draft.tip = 5

    #expect(draft.total == 38)
  }

  @Test func changingTotalEndsTyping() {
    var draft = ReceiptDraft.fixture()
    draft.addAdjustment(.tax)
    draft.beginEditing(.adjustment(.tax))

    draft.setTotal(99)
    draft.tax = 2

    #expect(draft.total == 99)
  }

  @Test func addingAnotherAdjustmentEndsTyping() {
    var draft = ReceiptDraft.fixture(total: 30.50)
    draft.addAdjustment(.tax)
    draft.beginEditing(.adjustment(.tax))

    draft.addAdjustment(.tip, amount: 0.50)
    draft.tax = 1

    #expect(draft.total == 31.50)
  }

  @Test func assigningItemsEndsTyping() throws {
    var draft = ReceiptDraft.fixture(total: 30.50)
    draft.addAdjustment(.tax)
    draft.beginEditing(.adjustment(.tax))
    let ownerID = draft.ownerID

    draft.toggleAssignment(of: [ownerID], to: try #require(draft.items.first?.id))
    draft.tax = 0.50
    draft.tax = 1

    #expect(draft.total == 31)
  }

  @Test func followingTotalRoundsToCents() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.tip = 0.8125

    #expect(draft.total == 5.31)
  }

  @Test func totalWithinHalfACentNeedsNoCorrection() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.tip = 0.8125
    draft.setTotal(5.31)

    #expect(draft.balance.isBalanced)
  }
}
