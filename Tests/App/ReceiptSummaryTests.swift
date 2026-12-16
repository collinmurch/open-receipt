import ReceiptKit
import XCTest

@testable import SplitKit
@testable import open_receipt

final class ReceiptSummaryTests: XCTestCase {
  func testTheLibraryShowsAnOlderReceiptsCalculatedTotal() throws {
    var document = try Self.saved(Self.manualDraft(items: [10]))
    document.receipt?.amounts.calculated = nil
    document.receipt?.amounts.total = DecimalString(Money.zero)

    XCTAssertEqual(try ReceiptSummary(document).total, 10)
  }

  func testTheLibraryShowsAnEnteredTotal() throws {
    let document = try Self.saved(ReceiptDraft.fixture(total: 35))

    XCTAssertEqual(try ReceiptSummary(document).total, 35)
  }

  /// A receipt being entered by hand, with an item for each of `items`.
  private static func manualDraft(items: [Money]) -> ReceiptDraft {
    var draft = ReceiptDraft(receipt: ParsedReceipt(currency: "USD"), backgroundStyle: .mint)
    for lineTotal in items {
      _ = draft.addItem(lineTotal: lineTotal)
    }
    return draft
  }

  private static func saved(_ draft: ReceiptDraft) throws -> ReceiptDocument {
    ReceiptDocument.pending(id: draft.id).updating(from: draft)
  }
}
