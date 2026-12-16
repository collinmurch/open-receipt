import UIKit
import XCTest

@testable import SplitKit
@testable import open_receipt

final class ReceiptCurrencySymbolTests: XCTestCase {
  func testSymbolNameUsesCurrencySign() {
    XCTAssertEqual(ReceiptCurrency.symbolName("EUR"), "eurosign")
  }

  func testSymbolNameIgnoresCase() {
    XCTAssertEqual(ReceiptCurrency.symbolName("gbp"), "sterlingsign")
  }

  func testSymbolNameUsesBanknoteWithoutSign() {
    XCTAssertEqual(ReceiptCurrency.symbolName("XAF"), "banknote")
  }

  func testSymbolNamesExist() {
    for code in Locale.commonISOCurrencyCodes {
      let name = ReceiptCurrency.symbolName(code)
      XCTAssertNotNil(UIImage(systemName: name), "\(code) uses missing symbol \(name)")
    }
  }
}
