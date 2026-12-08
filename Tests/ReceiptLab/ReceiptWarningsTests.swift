import ReceiptKit
import XCTest

@testable import ReceiptLab

final class ReceiptWarningsTests: XCTestCase {
  func testReportsTotalsThatDoNotReconcile() {
    let receipt = ParsedReceipt(subtotal: 73.93, tax: 3.26, total: 80)

    XCTAssertTrue(
      ReceiptWarnings.warnings(for: receipt).contains(ReceiptWarnings.unreconciledTotals))
  }

  func testAcceptsSavingsTakenAfterTheSubtotal() {
    let receipt = ParsedReceipt(subtotal: 73.93, tax: 3.26, savings: 0.89, total: 76.30)

    XCTAssertFalse(
      ReceiptWarnings.warnings(for: receipt).contains(ReceiptWarnings.unreconciledTotals))
  }

  func testAcceptsASubtotalPrintedAfterSavings() {
    let receipt = ParsedReceipt(subtotal: 73.93, tax: 3.26, savings: 0.89, total: 77.19)

    XCTAssertFalse(
      ReceiptWarnings.warnings(for: receipt).contains(ReceiptWarnings.unreconciledTotals))
  }

  func testReportsAMissingTotal() {
    XCTAssertTrue(
      ReceiptWarnings.warnings(for: ParsedReceipt()).contains(
        "No nonzero final total was extracted."))
  }
}
