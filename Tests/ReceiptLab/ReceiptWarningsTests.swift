import ReceiptKit
import Testing

@testable import ReceiptLab

struct ReceiptWarningsTests {
  @Test func reportsTotalsThatDoNotReconcile() {
    let receipt = ParsedReceipt(subtotal: 73.93, tax: 3.26, total: 80)

    #expect(ReceiptWarnings.warnings(for: receipt).contains(ReceiptWarnings.unreconciledTotals))
  }

  @Test func acceptsSavingsTakenAfterTheSubtotal() {
    let receipt = ParsedReceipt(subtotal: 73.93, tax: 3.26, savings: 0.89, total: 76.30)

    #expect(!ReceiptWarnings.warnings(for: receipt).contains(ReceiptWarnings.unreconciledTotals))
  }

  @Test func acceptsASubtotalPrintedAfterSavings() {
    let receipt = ParsedReceipt(subtotal: 73.93, tax: 3.26, savings: 0.89, total: 77.19)

    #expect(!ReceiptWarnings.warnings(for: receipt).contains(ReceiptWarnings.unreconciledTotals))
  }

  @Test func reportsAMissingTotal() {
    #expect(
      ReceiptWarnings.warnings(for: ParsedReceipt()).contains(
        "No nonzero final total was extracted."))
  }
}
