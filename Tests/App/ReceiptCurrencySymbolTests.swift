import Testing
import UIKit

@testable import SplitKit
@testable import open_receipt

struct ReceiptCurrencySymbolTests {
  @Test func symbolNameUsesCurrencySign() {
    #expect(ReceiptCurrency.symbolName("EUR") == "eurosign")
  }

  @Test func symbolNameIgnoresCase() {
    #expect(ReceiptCurrency.symbolName("gbp") == "sterlingsign")
  }

  @Test func symbolNameUsesBanknoteWithoutSign() {
    #expect(ReceiptCurrency.symbolName("XAF") == "banknote")
  }

  @Test func symbolNamesExist() {
    for code in Locale.commonISOCurrencyCodes {
      let name = ReceiptCurrency.symbolName(code)
      #expect(UIImage(systemName: name) != nil, "\(code) uses missing symbol \(name)")
    }
  }
}
