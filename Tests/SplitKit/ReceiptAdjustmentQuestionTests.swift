import ReceiptKit
import XCTest

@testable import SplitKit

final class ReceiptAdjustmentQuestionTests: XCTestCase {
  func testNewDraftAsksNothing() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    XCTAssertTrue(draft.unconfirmedAdjustments.isEmpty)
  }

  func testAsksAboutMissingTaxAndTip() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.askAboutMissingAdjustments()

    XCTAssertEqual(draft.unconfirmedAdjustments, [.tax, .tip])
  }

  func testDoesNotAskAboutTaxThatWasFound() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], tax: 0.40)

    draft.askAboutMissingAdjustments()

    XCTAssertEqual(draft.unconfirmedAdjustments, [.tip])
  }

  func testNeverAsksAboutSavings() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.askAboutMissingAdjustments()

    XCTAssertFalse(draft.unconfirmedAdjustments.contains(.savings))
  }

  func testConfirmingRecordsAmount() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()

    draft.confirm(.tip, amount: 0.90)

    XCTAssertEqual(draft.tip, 0.90)
  }

  func testConfirmingStopsAsking() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()

    draft.confirm(.tax, amount: 0.40)

    XCTAssertEqual(draft.unconfirmedAdjustments, [.tip])
  }

  func testConfirmingRaisesTotalThatAddedUp() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()

    draft.confirm(.tip, amount: 0.90)

    XCTAssertEqual(draft.total, 5.40)
  }

  func testConfirmingLeavesTotalThatDidNotAddUp() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], total: 4.90)
    draft.askAboutMissingAdjustments()

    draft.confirm(.tax, amount: 0.40)

    XCTAssertEqual(draft.total, 4.90)
    XCTAssertTrue(draft.balance.isBalanced)
  }

  func testStoppingAskingStopsAsking() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()

    draft.stopAsking(about: .tax)

    XCTAssertEqual(draft.unconfirmedAdjustments, [.tip])
  }

  func testStoppingAskingRecordsNothing() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()

    draft.stopAsking(about: .tax)

    XCTAssertFalse(draft.adjustments.contains(.tax))
  }

  func testStoppingAskingLeavesTotal() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()

    draft.stopAsking(about: .tip)

    XCTAssertEqual(draft.total, 4.50)
  }

  func testAnsweringChangesTheDraft() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()
    let before = draft

    draft.stopAsking(about: .tip)

    XCTAssertNotEqual(draft, before)
  }

  func testImpliedTaxIsWhatTotalHasBeyondSubtotal() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], total: 4.90)

    XCTAssertEqual(draft.impliedTax, 0.40)
  }

  func testNoImpliedTaxWhenTotalAddsUp() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    XCTAssertNil(draft.impliedTax)
  }

  func testNoImpliedTaxWhenTotalIsLess() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], total: 4)

    XCTAssertNil(draft.impliedTax)
  }

  func testNoImpliedTaxWhenSubtotalMissesAnItem() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], subtotal: 6.50, total: 7)

    XCTAssertNil(draft.impliedTax)
  }

  func testImpliedTipIsWhatTotalHasBeyondSubtotalAndTax() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 10], tax: 1, total: 13)

    XCTAssertEqual(draft.impliedTip, 2)
  }

  func testImpliedTipIgnoresItemsThatMissTheSubtotal() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 10], subtotal: 12, tax: 1, total: 15)

    XCTAssertEqual(draft.impliedTip, 2)
  }

  func testNoImpliedTipWhenTotalAddsUp() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 10], tax: 1)

    XCTAssertNil(draft.impliedTip)
  }

  func testNoImpliedTipWithoutPrintedSubtotal() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 10], subtotal: 0, total: 12)

    XCTAssertNil(draft.impliedTip)
  }

  func testNoImpliedTaxWithoutPrintedSubtotal() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], subtotal: 0, total: 4.90)

    XCTAssertNil(draft.impliedTax)
  }

  func testNoImpliedTaxWithoutItems() {
    let draft = ReceiptDraft(receipt: ParsedReceipt(subtotal: 4.50, total: 4.90))

    XCTAssertNil(draft.impliedTax)
  }

  func testAsksNothingWithoutItems() {
    var draft = ReceiptDraft(receipt: ParsedReceipt(total: 4.90))

    draft.askAboutMissingAdjustments()

    XCTAssertTrue(draft.unconfirmedAdjustments.isEmpty)
  }

  func testAsksNothingWhenItemsHaveNoPrices() {
    var draft = ReceiptDraft(
      receipt: ParsedReceipt(
        total: 4.90, items: [ReceiptItem(description: "Coffee", quantity: 1, lineTotal: 0)]))

    draft.askAboutMissingAdjustments()

    XCTAssertTrue(draft.unconfirmedAdjustments.isEmpty)
  }

  func testAsksWhenTotalWasNotRead() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], total: 0)

    draft.askAboutMissingAdjustments()

    XCTAssertEqual(draft.unconfirmedAdjustments, [.tax, .tip])
  }

  func testConfirmingRaisesTotalThatWasNotRead() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], total: 0)
    draft.askAboutMissingAdjustments()

    draft.confirm(.tip, amount: 0.90)

    XCTAssertEqual(draft.total, 5.40)
  }

  func testUnconfirmedAdjustmentsSurviveRoundTrip() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loaded = try ReceiptDraft(document: document)

    XCTAssertEqual(loaded.unconfirmedAdjustments, [.tax, .tip])
  }

  func testNothingToAskIsLeftOutOfDocument() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    XCTAssertNil(document.presentation.unconfirmedAdjustments)
  }

  func testDocumentSavedBeforeQuestionsAsksNothing() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    var json = try XCTUnwrap(
      JSONSerialization.jsonObject(with: encoder.encode(document)) as? [String: Any])
    var presentation = try XCTUnwrap(json["presentation"] as? [String: Any])
    presentation.removeValue(forKey: "unconfirmedAdjustments")
    json["presentation"] = presentation
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    let legacy = try decoder.decode(
      ReceiptDocument.self, from: JSONSerialization.data(withJSONObject: json))

    XCTAssertTrue(try ReceiptDraft(document: legacy).unconfirmedAdjustments.isEmpty)
  }
}
