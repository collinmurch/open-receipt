import Foundation
import ReceiptKit
import Testing

@testable import SplitKit

struct ReceiptDraftTipTests {
  @Test func choosingPercentageAddsTipOfIt() {
    var draft = ReceiptDraft.fixture()

    draft.setTipPercentage(20)

    #expect(draft.tip == 6)
    #expect(draft.tipPercentage == 20)
  }

  @Test func choosingPercentageMovesTotalThatAddedUp() {
    var draft = ReceiptDraft.fixture()

    draft.setTipPercentage(20)

    #expect(draft.total == 36)
  }

  @Test func choosingCustomKeepsAmount() {
    var draft = ReceiptDraft.fixture()
    draft.setTipPercentage(20)

    draft.setTipPercentage(nil)

    #expect(draft.tipPercentage == nil)
    #expect(draft.tip == 6)
  }

  @Test func enteringAmountEndsPercentage() {
    var draft = ReceiptDraft.fixture()
    draft.setTipPercentage(20)

    draft.tip = 5

    #expect(draft.tipPercentage == nil)
  }

  @Test func addingTipAmountEndsPercentage() {
    var draft = ReceiptDraft.fixture()
    draft.setTipPercentage(20)

    draft.addAdjustment(.tip, amount: 6)

    #expect(draft.tipPercentage == nil)
  }

  @Test func removingTipEndsPercentage() {
    var draft = ReceiptDraft.fixture()
    draft.setTipPercentage(20)

    draft.removeAdjustment(.tip)

    #expect(draft.tipPercentage == nil)
  }

  @Test func readTipIsAnAmount() {
    let draft = ReceiptDraft.fixture(tip: 6)

    #expect(draft.tipPercentage == nil)
  }

  @Test func percentageTipFollowsTaxAboveIt() {
    var draft = ReceiptDraft.fixture(tax: 3, order: [.tax, .tip, .savings])
    draft.setTipPercentage(20)

    draft.tax = 4

    #expect(draft.tip == 6.80)
  }

  @Test func percentageTipFollowingTaxMovesTotal() {
    var draft = ReceiptDraft.fixture(tax: 3, order: [.tax, .tip, .savings])
    draft.setTipPercentage(20)

    draft.tax = 4

    #expect(draft.total == 40.80)
  }

  @Test func percentageTipFollowsSubtotal() {
    var draft = ReceiptDraft.fixture()
    draft.setTipPercentage(20)

    draft.setSubtotal(40)

    #expect(draft.tip == 8)
  }

  @Test func percentageTipFollowsItemsWithoutSubtotal() {
    var draft = ReceiptDraft.fixture(subtotal: 0)
    draft.setTipPercentage(20)

    draft.items[1].lineTotal = 30

    #expect(draft.tip == 8)
  }

  @Test func percentageTipFollowsSavingsAboveIt() {
    var draft = ReceiptDraft.fixture(order: [.tax, .savings, .tip])
    draft.setTipPercentage(20)

    draft.savings = 5

    #expect(draft.tip == 5)
  }

  @Test func percentageTipFollowsCurrency() {
    var draft = ReceiptDraft.fixture(subtotal: 0)
    draft.items[0].lineTotal = 1015
    draft.items[1].lineTotal = 0
    draft.setTipPercentage(18)

    draft.currency = "JPY"

    #expect(draft.tip == 183)
  }

  @Test func percentageStaysChosenAsBaseChanges() {
    var draft = ReceiptDraft.fixture(tax: 3, order: [.tax, .tip, .savings])
    draft.setTipPercentage(20)

    draft.tax = 4

    #expect(draft.tipPercentage == 20)
  }

  @Test func enteredTipKeepsAmountAsBaseChanges() {
    var draft = ReceiptDraft.fixture(tax: 3, order: [.tax, .tip, .savings])
    draft.addAdjustment(.tip, amount: 6.60)

    draft.tax = 4

    #expect(draft.tip == 6.60)
  }

  @Test func percentageOfZeroBaseStaysChosen() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 0])

    draft.setTipPercentage(20)

    #expect(draft.tipPercentage == 20)
    #expect(draft.tip == 0)
  }

  @Test func percentagesRoundingAlikeStayDistinct() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 0.05])
    draft.setTipPercentage(18)

    draft.setTipPercentage(22)

    #expect(draft.tipPercentage == 22)
  }

  @Test func movingTinyTipKeepsItsPercentage() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 0.1], tax: 10)
    draft.setTipPercentage(20)

    draft.setAdjustmentOrder([.tax, .tip, .savings])

    #expect(draft.tip == 2.02)
  }

  @Test func movingEnteredTipAtPresetAmountKeepsIt() {
    var draft = ReceiptDraft.fixture(tax: 3)
    draft.addAdjustment(.tip, amount: 6)

    draft.setAdjustmentOrder([.tax, .tip, .savings])

    #expect(draft.tip == 6)
  }

  @Test func tipThatExplainsSavingsKeepsItsBase() {
    var draft = makeSavingsDraft()

    draft.setTipPercentage(18)

    #expect(draft.tip == 5.04)
    #expect(draft.tipBaseAmount == 28)
  }

  @Test func tipThatExplainsSavingsLeavesPrintedTotal() {
    var draft = makeSavingsDraft()

    draft.setTipPercentage(18)

    #expect(draft.total == 35.04)
  }

  @Test func tipThatExplainsSavingsBalancesReceipt() {
    var draft = makeSavingsDraft()

    draft.setTipPercentage(18)

    #expect(draft.balance.isBalanced)
  }

  @Test func tipThatExplainsSavingsKeepsItsBaseThroughEdits() {
    var draft = makeSavingsDraft()
    draft.setTipPercentage(18)

    draft.tax = 0

    #expect(draft.tip == 5.04)
    #expect(draft.total == 35.04)
  }

  @Test func tipThatExplainsSavingsIsCaptionedAsChosen() throws {
    var draft = makeSavingsDraft()
    draft.setTipPercentage(18)

    let caption = try #require(draft.tipCaption(for: draft.tip, percentage: 18))

    #expect(caption.hasPrefix(0.18.formatted(.percent.precision(.fractionLength(0...1)))))
  }

  @Test func tipOnSavingsInPricesFollowsTotal() {
    var draft = ReceiptDraft.fixture(
      subtotal: 0, savings: 2, total: 30, order: [.tax, .savings, .tip])

    draft.setTipPercentage(20)

    #expect(draft.tip == 6)
    #expect(draft.balance.isBalanced)
  }

  @Test func presetOfChosenPercentageIsTheTip() throws {
    var draft = makeSavingsDraft()
    draft.setTipPercentage(18)

    let preset = try #require(draft.tipPresets.first { $0.percentage == 18 })

    #expect(preset.amount == draft.tip)
  }

  @Test func confirmingTipPercentageStopsAsking() {
    var draft = ReceiptDraft.fixture()
    draft.askAboutMissingAdjustments()

    draft.confirmTip(percentage: 20)

    #expect(draft.tipPercentage == 20)
    #expect(!draft.unconfirmedAdjustments.contains(.tip))
  }

  /// A receipt without a subtotal whose total is $7.04 over its items after savings, which an 18%
  /// tip after savings explains only if the savings were already in the item prices.
  @Test func tipBaseBeforeTaxIsSubtotal() {
    let draft = ReceiptDraft.fixture(subtotal: 32, tax: 3)

    #expect(draft.tipBaseAmount == 32)
  }

  @Test func tipBaseWithoutSubtotalIsItems() {
    let draft = ReceiptDraft.fixture(subtotal: 0, tax: 3)

    #expect(draft.tipBaseAmount == 30)
  }

  @Test func tipBelowTaxAddsTax() {
    let draft = ReceiptDraft.fixture(tax: 3, order: [.tax, .tip, .savings])

    #expect(draft.tipBaseAmount == 33)
  }

  @Test func tipAboveSavingsLeavesThemOut() {
    let draft = ReceiptDraft.fixture(tax: 3, savings: 2, order: [.tax, .tip, .savings])

    #expect(draft.tipBaseAmount == 33)
  }

  @Test func tipBelowSavingsTakesThemOff() {
    let draft = ReceiptDraft.fixture(tax: 3, savings: 2, order: [.tax, .savings, .tip])

    #expect(draft.tipBaseAmount == 31)
  }

  @Test func tipBelowSavingsOnlyTakesThemOffSubtotal() {
    let draft = ReceiptDraft.fixture(savings: 2, order: [.savings, .tip, .tax])

    #expect(draft.tipBaseAmount == 28)
  }

  @Test func tipBelowSavingsInSubtotalLeavesSubtotal() {
    let draft = ReceiptDraft.fixture(tax: 3, savings: 2, total: 33, order: [.tax, .savings, .tip])

    #expect(draft.tipBaseAmount == 33)
  }

  @Test func tipBaseLeavesOutTip() {
    var draft = ReceiptDraft.fixture(tax: 3, order: [.tax, .tip, .savings])
    draft.tip = 6

    #expect(draft.tipBaseAmount == 33)
  }

  @Test func tipAboveTaxIsBeforeTax() {
    #expect(!ReceiptDraft.fixture(tax: 3).isTipAfterTax)
  }

  @Test func tipBelowTaxIsAfterTax() {
    #expect(ReceiptDraft.fixture(tax: 3, order: [.tax, .tip, .savings]).isTipAfterTax)
  }

  @Test func tipWithoutSavingsDoesNotNameThem() {
    #expect(ReceiptDraft.fixture(tax: 3).isTipAfterSavings == nil)
  }

  @Test func tipAboveSavingsTakenOffAfterSubtotalIsBeforeThem() {
    let draft = ReceiptDraft.fixture(tax: 3, savings: 2)

    #expect(draft.isTipAfterSavings == false)
  }

  @Test func tipAboveSavingsInSubtotalIsAfterThem() {
    let draft = ReceiptDraft.fixture(subtotal: 28, tax: 3, savings: 2, total: 31)

    #expect(draft.isTipAfterSavings == true)
  }

  @Test func tipBelowSavingsIsAfterThem() {
    let draft = ReceiptDraft.fixture(tax: 3, savings: 2, order: [.tax, .savings, .tip])

    #expect(draft.isTipAfterSavings == true)
  }

  @Test func movingSuggestedTipBelowTaxKeepsItsPercentage() {
    var draft = ReceiptDraft.fixture(tax: 3)
    draft.setTipPercentage(20)

    draft.setAdjustmentOrder([.tax, .tip, .savings])

    #expect(draft.adjustmentOrder == [.tax, .tip, .savings])
    #expect(draft.tip == 6.60)
  }

  @Test func movingSuggestedTipMovesTotal() {
    var draft = ReceiptDraft.fixture(tax: 3)
    draft.setTipPercentage(20)

    draft.setAdjustmentOrder([.tax, .tip, .savings])

    #expect(draft.total == 39.60)
  }

  @Test func movingSuggestedTipAboveTaxKeepsItsPercentage() {
    var draft = ReceiptDraft.fixture(tax: 3, order: [.tax, .tip, .savings])
    draft.setTipPercentage(20)

    draft.setAdjustmentOrder([.tip, .tax, .savings])

    #expect(draft.tip == 6)
  }

  @Test func movingSuggestedTipBelowSavingsKeepsItsPercentage() {
    var draft = ReceiptDraft.fixture(savings: 5)
    draft.setTipPercentage(20)

    draft.setAdjustmentOrder([.tax, .savings, .tip])

    #expect(draft.tip == 5)
  }

  @Test func movingCustomTipKeepsItsAmount() {
    var draft = ReceiptDraft.fixture(tax: 3)
    draft.addAdjustment(.tip, amount: 5)

    draft.setAdjustmentOrder([.tax, .tip, .savings])

    #expect(draft.tip == 5)
  }

  @Test func movingWithoutTipAddsNone() {
    var draft = ReceiptDraft.fixture(tax: 3)

    draft.setAdjustmentOrder([.tax, .tip, .savings])

    #expect(!draft.adjustments.contains(.tip))
  }

  @Test func orderMissingAnAdjustmentIsIgnored() {
    var draft = ReceiptDraft.fixture()

    draft.setAdjustmentOrder([.tax, .tip])

    #expect(draft.adjustmentOrder == [.tip, .tax, .savings])
  }

  @Test func orderBeforeTaxListsTipFirst() {
    #expect(ReceiptTotalAdjustment.order(tipBase: .beforeTax) == [.tip, .tax, .savings])
  }

  @Test func orderAfterTaxListsTaxFirst() {
    #expect(ReceiptTotalAdjustment.order(tipBase: .afterTax) == [.tax, .tip, .savings])
  }

  private func makeSavingsDraft() -> ReceiptDraft {
    ReceiptDraft.fixture(subtotal: 0, savings: 2, total: 35.04, order: [.tax, .savings, .tip])
  }
}
