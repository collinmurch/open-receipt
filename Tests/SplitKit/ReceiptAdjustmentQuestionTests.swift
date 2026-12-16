import Foundation
import ReceiptKit
import Testing

@testable import SplitKit

struct ReceiptAdjustmentQuestionTests {
  @Test func newDraftAsksNothing() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    #expect(draft.unconfirmedAdjustments.isEmpty)
  }

  @Test func asksAboutMissingTaxAndTip() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.askAboutMissingAdjustments()

    #expect(draft.unconfirmedAdjustments == [.tax, .tip])
  }

  @Test func doesNotAskAboutTaxThatWasFound() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], tax: 0.40)

    draft.askAboutMissingAdjustments()

    #expect(draft.unconfirmedAdjustments == [.tip])
  }

  @Test func neverAsksAboutSavings() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.askAboutMissingAdjustments()

    #expect(!draft.unconfirmedAdjustments.contains(.savings))
  }

  @Test func confirmingRecordsAmount() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()

    draft.confirm(.tip, amount: 0.90)

    #expect(draft.tip == 0.90)
  }

  @Test func confirmingStopsAsking() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()

    draft.confirm(.tax, amount: 0.40)

    #expect(draft.unconfirmedAdjustments == [.tip])
  }

  @Test func confirmingRaisesTotalThatAddedUp() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()

    draft.confirm(.tip, amount: 0.90)

    #expect(draft.total == 5.40)
  }

  @Test func confirmingLeavesTotalThatDidNotAddUp() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], total: 4.90)
    draft.askAboutMissingAdjustments()

    draft.confirm(.tax, amount: 0.40)

    #expect(draft.total == 4.90)
    #expect(draft.balance.isBalanced)
  }

  @Test func stoppingAskingStopsAsking() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()

    draft.stopAsking(about: .tax)

    #expect(draft.unconfirmedAdjustments == [.tip])
  }

  @Test func stoppingAskingRecordsNothing() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()

    draft.stopAsking(about: .tax)

    #expect(!draft.adjustments.contains(.tax))
  }

  @Test func stoppingAskingLeavesTotal() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()

    draft.stopAsking(about: .tip)

    #expect(draft.total == 4.50)
  }

  @Test func answeringChangesTheDraft() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()
    let before = draft

    draft.stopAsking(about: .tip)

    #expect(draft != before)
  }

  @Test func impliedTaxIsWhatTotalHasBeyondSubtotal() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], total: 4.90)

    #expect(draft.impliedTax == 0.40)
  }

  @Test func noImpliedTaxWhenTotalAddsUp() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    #expect(draft.impliedTax == nil)
  }

  @Test func noImpliedTaxWhenTotalIsLess() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], total: 4)

    #expect(draft.impliedTax == nil)
  }

  @Test func noImpliedTaxWhenSubtotalMissesAnItem() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], subtotal: 6.50, total: 7)

    #expect(draft.impliedTax == nil)
  }

  @Test func impliedTipIsWhatTotalHasBeyondSubtotalAndTax() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 10], tax: 1, total: 13)

    #expect(draft.impliedTip == 2)
  }

  @Test func impliedTipIgnoresItemsThatMissTheSubtotal() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 10], subtotal: 12, tax: 1, total: 15)

    #expect(draft.impliedTip == 2)
  }

  @Test func noImpliedTipWhenTotalAddsUp() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 10], tax: 1)

    #expect(draft.impliedTip == nil)
  }

  @Test func noImpliedTipWithoutPrintedSubtotal() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 10], subtotal: 0, total: 12)

    #expect(draft.impliedTip == nil)
  }

  @Test func noImpliedTaxWithoutPrintedSubtotal() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], subtotal: 0, total: 4.90)

    #expect(draft.impliedTax == nil)
  }

  @Test func noImpliedTaxWithoutItems() {
    let draft = ReceiptDraft(receipt: ParsedReceipt(subtotal: 4.50, total: 4.90))

    #expect(draft.impliedTax == nil)
  }

  @Test func asksNothingWithoutItems() {
    var draft = ReceiptDraft(receipt: ParsedReceipt(total: 4.90))

    draft.askAboutMissingAdjustments()

    #expect(draft.unconfirmedAdjustments.isEmpty)
  }

  @Test func asksNothingWhenItemsHaveNoPrices() {
    var draft = ReceiptDraft(
      receipt: ParsedReceipt(
        total: 4.90, items: [ReceiptItem(description: "Coffee", quantity: 1, lineTotal: 0)]))

    draft.askAboutMissingAdjustments()

    #expect(draft.unconfirmedAdjustments.isEmpty)
  }

  @Test func asksWhenTotalWasNotRead() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], total: 0)

    draft.askAboutMissingAdjustments()

    #expect(draft.unconfirmedAdjustments == [.tax, .tip])
  }

  @Test func confirmingRaisesTotalThatWasNotRead() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5], total: 0)
    draft.askAboutMissingAdjustments()

    draft.confirm(.tip, amount: 0.90)

    #expect(draft.total == 5.40)
  }

  @Test func unconfirmedAdjustmentsSurviveRoundTrip() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    let loaded = try ReceiptDraft(document: document)

    #expect(loaded.unconfirmedAdjustments == [.tax, .tip])
  }

  @Test func nothingToAskIsLeftOutOfDocument() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    #expect(document.presentation.unconfirmedAdjustments == nil)
  }

  @Test func documentSavedBeforeQuestionsAsksNothing() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.askAboutMissingAdjustments()
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    var json = try #require(
      JSONSerialization.jsonObject(with: encoder.encode(document)) as? [String: Any])
    var presentation = try #require(json["presentation"] as? [String: Any])
    presentation.removeValue(forKey: "unconfirmedAdjustments")
    json["presentation"] = presentation
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    let legacy = try decoder.decode(
      ReceiptDocument.self, from: JSONSerialization.data(withJSONObject: json))

    #expect(try ReceiptDraft(document: legacy).unconfirmedAdjustments.isEmpty)
  }
}
