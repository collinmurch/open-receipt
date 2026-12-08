import FoundationModels
import XCTest

#if SWIFT_PACKAGE
  @testable import ReceiptKit
#else
  @testable import open_receipt
#endif

final class ReceiptStreamGuardTests: XCTestCase {
  func testReceiptWithChargesKeepsReading() {
    XCTAssertNil(ReceiptStreamGuard.cutoff(lineTotals: [4.50, 3.25, 12.00, nil]))
  }

  func testShortZeroRunKeepsReading() {
    let lineTotals: [Money?] = [4.50] + Array(repeating: 0, count: 7) + [nil]

    XCTAssertNil(ReceiptStreamGuard.cutoff(lineTotals: lineTotals))
  }

  func testZeroRunStopsBeforeTheRun() {
    let lineTotals: [Money?] = [4.50, 3.25] + Array(repeating: 0, count: 8) + [nil]

    XCTAssertEqual(ReceiptStreamGuard.cutoff(lineTotals: lineTotals), 2)
  }

  func testRowStillBeingWrittenIsNotCounted() {
    let lineTotals: [Money?] = [4.50] + Array(repeating: 0, count: 7) + [0]

    XCTAssertNil(ReceiptStreamGuard.cutoff(lineTotals: lineTotals))
  }

  func testFinishedRowWithoutAmountCountsAsZero() {
    let lineTotals: [Money?] = [4.50] + Array(repeating: nil, count: 8) + [nil]

    XCTAssertEqual(ReceiptStreamGuard.cutoff(lineTotals: lineTotals), 1)
  }

  func testZerosBetweenChargesDoNotAccumulate() {
    let run: [Money?] = Array(repeating: 0, count: 5)
    let lineTotals: [Money?] = run + [1.00] + run + [nil]

    XCTAssertNil(ReceiptStreamGuard.cutoff(lineTotals: lineTotals))
  }

  func testItemCapStopsARepeatingChargeLoop() {
    let lineTotals: [Money?] =
      Array(repeating: 2.00, count: ReceiptStreamGuard.maximumItemCount) + [nil]

    XCTAssertEqual(
      ReceiptStreamGuard.cutoff(lineTotals: lineTotals), ReceiptStreamGuard.maximumItemCount)
  }

  func testReconciledCountStopsAtTheSubtotal() {
    XCTAssertEqual(
      ReceiptStreamGuard.reconciledCount(
        lineTotals: [10.00, 5.00, 1.50, 16.50, 3.00], subtotal: 16.50, savings: 0),
      3)
  }

  func testReconciledCountAcceptsSubtotalBeforeSavings() {
    XCTAssertEqual(
      ReceiptStreamGuard.reconciledCount(
        lineTotals: [10.00, 6.00, 20.00], subtotal: 15.00, savings: 1.00),
      2)
  }

  func testReconciledCountIsNilWhenNoPrefixMatches() {
    XCTAssertNil(
      ReceiptStreamGuard.reconciledCount(
        lineTotals: [10.00, 5.00], subtotal: 99.00, savings: 0))
  }

  func testReconciledCountIsNilWithoutSubtotal() {
    XCTAssertNil(
      ReceiptStreamGuard.reconciledCount(lineTotals: [10.00], subtotal: 0, savings: 0))
  }

  func testSalvageDropsSummaryRowsCopiedAfterTheItems() throws {
    let partial = try partialResponse(
      subtotal: 30.00,
      items: [("Noodles", 18.00), ("Tea", 12.00), ("Tax", 2.40), ("Total", 32.40)])

    let response = ReceiptModelContract.response(salvaging: partial, itemCount: 4)

    XCTAssertEqual(response.items.map(\.description), ["Noodles", "Tea"])
    XCTAssertEqual(response.subtotal, 30.00)
  }

  func testSalvageKeepsRowsWhenNothingReconciles() throws {
    let partial = try partialResponse(
      subtotal: 99.00, items: [("Noodles", 18.00), ("Tea", 12.00), ("Header", 0)])

    let response = ReceiptModelContract.response(salvaging: partial, itemCount: 2)

    XCTAssertEqual(response.items.map(\.description), ["Noodles", "Tea"])
  }

  func testSalvageKeepsSummaryFields() throws {
    let partial = try partialResponse(subtotal: 30.00, items: [("Noodles", 30.00)])

    let receipt = ReceiptModelContract.receipt(
      from: ReceiptModelContract.response(salvaging: partial, itemCount: 1))

    XCTAssertEqual(receipt.merchantName, "Noodle Bar")
    XCTAssertEqual(receipt.tax, 2.40)
    XCTAssertEqual(receipt.total, 32.40)
  }

  private func partialResponse(
    subtotal: Double,
    items: [(String, Double)]
  ) throws -> ReceiptModelContract.Response.PartiallyGenerated {
    let object: [String: Any] = [
      "merchantName": "Noodle Bar",
      "date": "2026-12-07",
      "subtotal": subtotal,
      "tip": 0,
      "savings": 0,
      "total": 32.40,
      "currency": "USD",
      "taxComponents": [["label": "Tax", "amount": 2.40]],
      "items": items.map { ["description": $0.0, "quantity": 1, "lineTotal": $0.1] },
    ]
    let json = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    return try ReceiptModelContract.Response.PartiallyGenerated(GeneratedContent(json: json))
  }
}
