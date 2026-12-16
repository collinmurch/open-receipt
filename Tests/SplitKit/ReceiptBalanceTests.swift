import ReceiptKit
import Testing

@testable import SplitKit

struct ReceiptBalanceTests {
  @Test func receiptThatAddsUpIsBalanced() {
    let balance = ReceiptBalance(input(items: [10, 20], subtotal: 30, tax: 3, total: 33))

    #expect(balance.isBalanced)
    #expect(balance.subtotalDifference == 0)
    #expect(balance.totalDifference == 0)
  }

  @Test func itemsShortOfSubtotalAreTheSubtotalDifference() {
    let balance = ReceiptBalance(input(items: [10, 20], subtotal: 35, tax: 3, total: 38))

    #expect(balance.subtotalDifference == 5)
    #expect(balance.totalDifference == 0)
  }

  @Test func itemsOverSubtotalAreNegative() {
    let balance = ReceiptBalance(input(items: [10, 20], subtotal: 25, tax: 3, total: 28))

    #expect(balance.subtotalDifference == -5)
  }

  @Test func totalIsCheckedAgainstPrintedSubtotal() {
    let balance = ReceiptBalance(input(items: [10, 20], subtotal: 35, tax: 3, total: 39.50))

    #expect(balance.calculatedTotal == 38)
    #expect(balance.totalDifference == 1.50)
  }

  @Test func missingSubtotalChecksTotalAgainstItems() {
    let balance = ReceiptBalance(input(items: [10, 20], subtotal: 0, tax: 3, total: 34))

    #expect(balance.printedSubtotal == nil)
    #expect(balance.calculatedSubtotal == nil)
    #expect(balance.subtotalDifference == 0)
    #expect(balance.totalDifference == 1)
  }

  @Test func missingSubtotalShowsItemsAsSubtotal() {
    let balance = ReceiptBalance(input(items: [10, 20], subtotal: 0, total: 30))

    #expect(balance.subtotal == 30)
  }

  @Test func differenceWithinHalfAUnitIsBalanced() {
    let balance = ReceiptBalance(input(items: [4.50], subtotal: 4.50, tip: 0.8125, total: 5.31))

    #expect(balance.isBalanced)
  }

  @Test func savingsAfterSubtotalLowerTotal() {
    let balance = ReceiptBalance(
      input(items: [10, 20], subtotal: 30, tax: 3, savings: 2, total: 31))

    #expect(balance.isBalanced)
    #expect(balance.placement == .afterSubtotal)
    #expect(balance.subtractsSavingsFromSubtotal)
    #expect(balance.subtractsSavingsFromItems)
  }

  @Test func savingsInItemPricesUnderGrossSubtotal() {
    let balance = ReceiptBalance(
      input(items: [10, 20], subtotal: 32, tax: 3, savings: 2, total: 33))

    #expect(balance.isBalanced)
    #expect(balance.placement.isInItems)
    #expect(!balance.placement.isInSubtotal)
    #expect(balance.subtractsSavingsFromSubtotal)
    #expect(!balance.subtractsSavingsFromItems)
  }

  @Test func savingsAlreadyInItemsAndSubtotal() {
    let balance = ReceiptBalance(
      input(items: [10, 20], subtotal: 30, tax: 3, savings: 2, total: 33))

    #expect(balance.isBalanced)
    #expect(!balance.subtractsSavingsFromSubtotal)
    #expect(!balance.subtractsSavingsFromItems)
  }

  @Test func savingsTakenOffBeforeSubtotal() {
    let balance = ReceiptBalance(
      input(items: [10, 20], subtotal: 28, tax: 3, savings: 2, total: 31))

    #expect(balance.isBalanced)
    #expect(!balance.subtractsSavingsFromSubtotal)
    #expect(balance.subtractsSavingsFromItems)
  }

  @Test func savingsInItemsWithoutSubtotal() {
    let balance = ReceiptBalance(
      input(items: [10, 20], subtotal: 0, tax: 3, savings: 2, total: 33))

    #expect(balance.isBalanced)
    #expect(!balance.subtractsSavingsFromSubtotal)
  }

  @Test func unexplainedSavingsAreReadAfterSubtotal() {
    let balance = ReceiptBalance(
      input(items: [10, 20], subtotal: 40, tax: 3, savings: 2, total: 50))

    #expect(balance.placement == .afterSubtotal)
  }

  @Test func placementCanBeGiven() {
    let balance = ReceiptBalance(
      input(items: [10, 20], subtotal: 30, tax: 3, savings: 2, total: 33),
      placement: .afterSubtotal)

    #expect(balance.totalDifference == 2)
  }

  @Test func differencesUseCurrencyUnits() {
    let balance = ReceiptBalance(
      input(items: [1000], subtotal: 1000, tax: 80, total: 1081, currency: "JPY"))

    #expect(balance.totalDifferenceUnits == 1)
  }

  private func input(
    items: [Money],
    subtotal: Money,
    tax: Money = 0,
    tip: Money = 0,
    savings: Money = 0,
    total: Money,
    currency: String = "USD"
  ) -> ReceiptSplitInput {
    ReceiptSplitInput(
      items: items.map {
        ReceiptDraftItem(item: ReceiptItem(description: "Item", quantity: 1, lineTotal: $0))
      },
      participants: [],
      subtotal: subtotal,
      adjustments: ReceiptTotalAdjustments(tax: tax, tip: tip, savings: savings),
      total: total,
      currency: currency,
      adjustmentMethod: .proportional)
  }
}
