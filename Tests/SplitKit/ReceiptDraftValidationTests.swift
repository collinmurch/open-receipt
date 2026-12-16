import ReceiptKit
import Testing

@testable import SplitKit

struct ReceiptDraftValidationTests {
  @Test func emptyItemNameProducesValidationIssue() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.items[0].description = "  "

    #expect(draft.issues.contains(.missingItemDescription(draft.items[0].id)))
  }

  @Test func nonPositiveQuantityProducesValidationIssue() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.items[0].quantity = 0

    #expect(draft.issues.contains(.invalidItemQuantity(draft.items[0].id)))
  }

  @Test func validItemHasNoValidationIssues() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    #expect(draft.items[0].issues.isEmpty)
  }

  @Test func itemReportsEachInvalidField() {
    var item = ReceiptDraft.fixture(items: ["Coffee": 4.5]).items[0]
    item.description = ""
    item.quantity = -1

    #expect(item.issues == [.missingItemDescription(item.id), .invalidItemQuantity(item.id)])
  }

  @Test func invalidCurrencyProducesValidationIssue() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.currency = "US"

    #expect(draft.issues.contains(.invalidCurrency))
  }

  @Test func itemIssuesAreShownBesideTheirItem() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.items[0].description = ""
    let id = draft.items[0].id

    #expect(issues(of: draft, at: .item(id)) == [.missingItemDescription(id)])
  }

  @Test func itemIssuesStayOffOtherRows() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.items[0].description = ""

    #expect(issues(of: draft, at: .amount(.total)).isEmpty)
  }

  @Test func negativeSubtotalIsShownBesideSubtotal() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.setSubtotal(-1)

    #expect(issues(of: draft, at: .amount(.subtotal)) == [.negativeAmount(.subtotal)])
  }

  @Test func negativeTaxIsShownBesideTax() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.tax = -1

    #expect(
      issues(of: draft, at: .amount(.adjustment(.tax))) == [.negativeAmount(.adjustment(.tax))])
  }

  @Test func removedAdjustmentHasNoIssues() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.tip = -1
    draft.removeAdjustment(.tip)

    #expect(issues(of: draft, at: .amount(.adjustment(.tip))).isEmpty)
  }

  @Test func zeroTotalIsShownBesideTotal() {
    let draft = ReceiptDraft(receipt: ParsedReceipt(currency: "USD"))

    #expect(issues(of: draft, at: .amount(.total)) == [.zeroTotal])
  }

  @Test func clearedTotalWithItemsIsNotZero() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.setTotal(0)

    #expect(issues(of: draft, at: .amount(.total)).isEmpty)
  }

  @Test func invalidCurrencyIsShownBesideCurrency() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.currency = "US"

    #expect(issues(of: draft, at: .currency) == [.invalidCurrency])
  }

  /// The issues `draft` shows beside one row.
  private func issues(of draft: ReceiptDraft, at location: ReceiptIssueLocation) -> [ReceiptIssue] {
    draft.issues.filter { $0.location == location }
  }
}
