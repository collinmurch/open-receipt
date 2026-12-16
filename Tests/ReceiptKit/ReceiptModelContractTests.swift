import Foundation
import FoundationModels
import Testing

@testable import ReceiptKit

@Generable
private struct ItemsFirst {
  let items: [String]
  let total: Double
}

@Generable
private struct TotalFirst {
  let total: Double
  let items: [String]
}

struct ReceiptModelContractTests {
  @Test func decodesReceiptResponse() throws {
    let receipt = try decodedReceipt(responseData())

    #expect(receipt.merchantName == "Target")
    #expect(receipt.currency == "USD")
    #expect(receipt.total == 77.19)
    #expect(receipt.items.count == 2)
    #expect(receipt.payment?.last4 == "1067")
  }

  @Test func encodedResponseDecodesToSameReceipt() throws {
    let response = try JSONDecoder().decode(
      ReceiptModelContract.Response.self, from: responseData())
    let receipt = try decodedReceipt(JSONEncoder().encode(response))

    #expect(receipt.merchantName == "Target")
    #expect(receipt.total == 77.19)
    #expect(receipt.items.count == 2)
    #expect(receipt.payment?.authCode == "111121")
  }

  @Test func encodedResponseWithoutPaymentDecodes() throws {
    var object = try #require(JSONSerialization.jsonObject(with: responseData()) as? [String: Any])
    object["payment"] = nil
    let response = try JSONDecoder().decode(
      ReceiptModelContract.Response.self,
      from: JSONSerialization.data(withJSONObject: object))
    let receipt = try decodedReceipt(JSONEncoder().encode(response))

    #expect(receipt.payment == nil)
  }

  // Generation schemas only exist at runtime on macOS, so these run with the SPM tests.
  #if os(macOS)
    @Test func requestDescriptionIncludesTheResponseSchema() {
      #expect(ReceiptModelContract.requestDescription.contains("taxComponents"))
    }

    @Test func requestDescriptionIncludesTheGenerationOptions() {
      #expect(ReceiptModelContract.requestDescription.contains("greedy"))
    }

    @Test func schemaDescriptionChangesWithPropertyOrder() {
      #expect(
        ReceiptModelContract.description(of: ItemsFirst.generationSchema)
          != ReceiptModelContract.description(of: TotalFirst.generationSchema))
    }
  #endif

  @Test func instructionsKeepProductTaxRowsInTheItemSection() {
    #expect(
      ReceiptModelContract.instructions.contains(
        "A tax, fee, or deposit row printed under a product, before the next product, is an item."
      ))
  }

  @Test func instructionsLimitTaxComponentsToTheSummary() {
    #expect(
      ReceiptModelContract.instructions.contains(
        "TaxComponents contains only tax lines printed in the receipt summary after the subtotal, which the subtotal does not include. Never return them as items."
      ))
  }

  @Test func instructionsRecheckItemRowsAgainstPrintedSubtotal() {
    #expect(
      ReceiptModelContract.instructions.contains(
        "If they do not reconcile, recheck the item section for omitted or duplicated rows."))
  }

  @Test func instructionsMergeProductDetailRows() {
    #expect(
      ReceiptModelContract.instructions.contains(
        "Do not return them as separate items."))
  }

  @Test func instructionsExcludeZeroAndSavingsRows() {
    #expect(
      ReceiptModelContract.instructions.contains(
        "Do not return zero-value rows or discount and savings rows as items."))
  }

  @Test func dropsZeroValueItems() throws {
    let receipt = try decodedReceipt(
      responseData(items: [
        ["description": "Ketel one", "quantity": 1, "lineTotal": 22],
        ["description": "Espresso Martini", "quantity": 1, "lineTotal": 0],
      ]))

    #expect(receipt.items.map(\.description) == ["Ketel one"])
  }

  @Test func keepsNegativeItems() throws {
    let receipt = try decodedReceipt(
      responseData(items: [
        ["description": "Bottle Return", "quantity": 1, "lineTotal": -0.10]
      ]))

    #expect(receipt.items.map(\.lineTotal) == [-0.10])
  }

  @Test func keepsPositivePrintedSavings() throws {
    let receipt = try decodedReceipt(responseData(savings: 0.89))

    #expect(receipt.savings == 0.89)
  }

  @Test func normalizesNegativePrintedSavings() throws {
    let receipt = try decodedReceipt(responseData(savings: -0.89))

    #expect(receipt.savings == 0.89)
  }

  @Test func addsPrintedTaxComponents() throws {
    let receipt = try decodedReceipt(
      responseData(taxAmounts: [0.51, 7.11, 0.40, 0.10]))

    #expect(receipt.tax == 8.12)
  }

  @Test func addsTaxComponentsAsDecimals() throws {
    let receipt = try decodedReceipt(
      responseData(taxAmounts: [0.10, 0.20]))

    #expect(receipt.tax == 0.3)
  }

  private func decodedReceipt(_ data: Data) throws -> ParsedReceipt {
    ReceiptModelContract.receipt(
      from: try JSONDecoder().decode(ReceiptModelContract.Response.self, from: data))
  }

  private func responseData(
    total: Double = 77.19,
    savings: Double = 0,
    taxAmounts: [Double] = [3.26],
    items: [[String: Any]] = [
      ["description": "Diet Coke", "quantity": 1, "lineTotal": 8.89],
      ["description": "GG Sauce", "quantity": 1, "lineTotal": 3.29],
    ]
  ) throws -> Data {
    try JSONSerialization.data(withJSONObject: [
      "merchantName": " Target ",
      "date": "2026-04-11",
      "subtotal": 73.93,
      "taxComponents": taxAmounts.map { ["label": "Tax", "amount": $0] },
      "tip": 0,
      "savings": savings,
      "total": total,
      "currency": "usd",
      "payment": ["method": "VISA", "last4": "1067", "authCode": "111121"],
      "items": items,
    ])
  }
}
