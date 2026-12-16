import ReceiptKit
import XCTest

@testable import SplitKit

@MainActor
final class ReceiptDraftValidationTests: XCTestCase {
  func testEmptyItemNameProducesValidationIssue() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.items[0].description = "  "

    XCTAssertTrue(
      draft.issues.contains(.missingItemDescription(draft.items[0].id)))
  }

  func testNonPositiveQuantityProducesValidationIssue() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.items[0].quantity = 0

    XCTAssertTrue(draft.issues.contains(.invalidItemQuantity(draft.items[0].id)))
  }

  func testValidItemHasNoValidationIssues() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    XCTAssertTrue(draft.items[0].issues.isEmpty)
  }

  func testItemReportsEachInvalidField() {
    var item = ReceiptDraft.fixture(items: ["Coffee": 4.5]).items[0]
    item.description = ""
    item.quantity = -1

    XCTAssertEqual(
      item.issues, [.missingItemDescription(item.id), .invalidItemQuantity(item.id)])
  }

  func testInvalidCurrencyProducesValidationIssue() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.currency = "US"

    XCTAssertTrue(draft.issues.contains(.invalidCurrency))
  }

  func testItemIssuesAreShownBesideTheirItem() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.items[0].description = ""
    let id = draft.items[0].id

    XCTAssertEqual(issues(of: draft, at: .item(id)), [.missingItemDescription(id)])
  }

  func testItemIssuesStayOffOtherRows() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.items[0].description = ""

    XCTAssertTrue(issues(of: draft, at: .amount(.total)).isEmpty)
  }

  func testNegativeSubtotalIsShownBesideSubtotal() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.setSubtotal(-1)

    XCTAssertEqual(issues(of: draft, at: .amount(.subtotal)), [.negativeAmount(.subtotal)])
  }

  func testNegativeTaxIsShownBesideTax() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.tax = -1

    XCTAssertEqual(
      issues(of: draft, at: .amount(.adjustment(.tax))), [.negativeAmount(.adjustment(.tax))])
  }

  func testRemovedAdjustmentHasNoIssues() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.tip = -1
    draft.removeAdjustment(.tip)

    XCTAssertTrue(issues(of: draft, at: .amount(.adjustment(.tip))).isEmpty)
  }

  func testZeroTotalIsShownBesideTotal() {
    let draft = ReceiptDraft(receipt: ParsedReceipt(currency: "USD"))

    XCTAssertEqual(issues(of: draft, at: .amount(.total)), [.zeroTotal])
  }

  func testClearedTotalWithItemsIsNotZero() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.setTotal(0)

    XCTAssertTrue(issues(of: draft, at: .amount(.total)).isEmpty)
  }

  func testInvalidCurrencyIsShownBesideCurrency() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.currency = "US"

    XCTAssertEqual(issues(of: draft, at: .currency), [.invalidCurrency])
  }

  /// The issues `draft` shows beside one row.
  private func issues(of draft: ReceiptDraft, at location: ReceiptIssueLocation) -> [ReceiptIssue] {
    draft.issues.filter { $0.location == location }
  }
}
