import ReceiptKit
import Testing

@testable import ReceiptLab

struct FixtureEvaluatorTests {
  @Test func acceptsMinorOCRDriftWhenAmountMatches() throws {
    let evaluation = FixtureEvaluator.evaluate(
      actual: ParsedReceipt(
        items: [ReceiptItem(description: "JFRGDN BANANA FRR RINGS", quantity: 1, lineTotal: 3.99)]),
      expected: ExpectedReceipt(
        items: [ExpectedItem(rawName: "JFGRDN BANANA PPR RINGS", lineTotal: 3.99)]))

    let check = try #require(evaluation.checks.first { $0.field == "items[0].name" })
    #expect(check.status == .pass)
  }

  @Test func rejectsUnrelatedNameWhenAmountMatches() throws {
    let evaluation = FixtureEvaluator.evaluate(
      actual: ParsedReceipt(
        items: [ReceiptItem(description: "DISH SOAP", quantity: 1, lineTotal: 3.99)]),
      expected: ExpectedReceipt(
        items: [ExpectedItem(rawName: "JFGRDN BANANA PPR RINGS", lineTotal: 3.99)]))

    let check = try #require(evaluation.checks.first { $0.field == "items[0].name" })
    #expect(check.status == .fail)
  }

  @Test func requiresExactItemCountWithoutDetailedItems() throws {
    let evaluation = FixtureEvaluator.evaluate(
      actual: ParsedReceipt(
        items: [ReceiptItem(description: "BANANA", quantity: 1, lineTotal: 1.08)]),
      expected: ExpectedReceipt(itemCount: 3))

    let check = try #require(evaluation.checks.first { $0.field == "itemCount" })
    #expect(check.status == .fail)
    #expect(check.detail == "Δ -2")
  }

  @Test func acceptsDerivedUnitPriceWithinTolerance() throws {
    let evaluation = FixtureEvaluator.evaluate(
      actual: ParsedReceipt(
        items: [ReceiptItem(description: "BANANAS", quantity: 2, lineTotal: 3.00)]),
      expected: ExpectedReceipt(
        amountTolerance: 0.01,
        items: [
          ExpectedItem(rawName: "BANANAS", lineTotal: 3.00, unitPrice: 1.50)
        ]))

    let check = try #require(evaluation.checks.first { $0.field == "items[0].unitPrice" })
    #expect(check.status == .pass)
  }

  @Test func rejectsIncorrectDerivedUnitPrice() throws {
    let evaluation = FixtureEvaluator.evaluate(
      actual: ParsedReceipt(
        items: [ReceiptItem(description: "BANANAS", quantity: 2, lineTotal: 3.00)]),
      expected: ExpectedReceipt(
        amountTolerance: 0.01,
        items: [
          ExpectedItem(rawName: "BANANAS", lineTotal: 3.00, unitPrice: 1.25)
        ]))

    let check = try #require(evaluation.checks.first { $0.field == "items[0].unitPrice" })
    #expect(check.status == .fail)
  }

  @Test func explicitEmptyItemsRejectsParsedItems() throws {
    let evaluation = FixtureEvaluator.evaluate(
      actual: ParsedReceipt(
        items: [ReceiptItem(description: "BANANAS", quantity: 1, lineTotal: 1.50)]),
      expected: ExpectedReceipt(items: []))

    let summary = try #require(evaluation.checks.first { $0.field == "itemAmounts" })
    let extra = try #require(evaluation.checks.first { $0.field == "items.extra[0]" })
    #expect(summary.status == .fail)
    #expect(extra.status == .fail)
  }
}
