import XCTest

@testable import SplitKit
@testable import open_receipt

final class SettingsTests: XCTestCase {
  private var defaults: UserDefaults!

  override func setUp() {
    super.setUp()
    defaults = isolatedDefaults()
  }

  func testCurrencyIsUSDWhenUnset() {
    XCTAssertEqual(Settings.defaultCurrency.value(in: defaults), "USD")
  }

  func testCurrencyUsesStoredCode() {
    defaults.set("EUR", forKey: Settings.defaultCurrency.key)

    XCTAssertEqual(Settings.defaultCurrency.value(in: defaults), "EUR")
  }

  func testCurrencyIgnoresInvalidStoredCode() {
    defaults.set("euro", forKey: Settings.defaultCurrency.key)

    XCTAssertEqual(Settings.defaultCurrency.value(in: defaults), "USD")
  }

  func testSplitMethodIsProportionalWhenUnset() {
    XCTAssertEqual(Settings.adjustmentSplitMethod.value(in: defaults), .proportional)
  }

  func testSplitMethodUsesStoredMethod() {
    defaults.set("even", forKey: Settings.adjustmentSplitMethod.key)

    XCTAssertEqual(Settings.adjustmentSplitMethod.value(in: defaults), .even)
  }

  func testSplitMethodIgnoresInvalidStoredMethod() {
    defaults.set("weighted", forKey: Settings.adjustmentSplitMethod.key)

    XCTAssertEqual(Settings.adjustmentSplitMethod.value(in: defaults), .proportional)
  }

  func testTipBaseStartsBeforeTax() {
    XCTAssertEqual(Settings.tipBase.value(in: defaults), .beforeTax)
  }

  func testTipBaseUsesStoredChoice() {
    defaults.set(TipBase.afterTax.rawValue, forKey: Settings.tipBase.key)

    XCTAssertEqual(Settings.tipBase.value(in: defaults), .afterTax)
  }

  func testTipBaseIgnoresUnknownChoice() {
    defaults.set("withTip", forKey: Settings.tipBase.key)

    XCTAssertEqual(Settings.tipBase.value(in: defaults), .beforeTax)
  }

  func testTipPercentagesStartAtInitialSuggestions() {
    XCTAssertEqual(ReceiptPreferences.current(in: defaults).suggestedTipPercentages, [18, 20, 22])
  }

  func testTipPercentagesUseStoredValue() {
    defaults.set(25, forKey: Settings.tipPercentages[2].key)

    XCTAssertEqual(ReceiptPreferences.current(in: defaults).suggestedTipPercentages, [18, 20, 25])
  }

  func testTipPercentagesAreSorted() {
    defaults.set(30, forKey: Settings.tipPercentages[0].key)

    XCTAssertEqual(ReceiptPreferences.current(in: defaults).suggestedTipPercentages, [20, 22, 30])
  }

  func testTipPercentagesDropRepeats() {
    defaults.set(20, forKey: Settings.tipPercentages[0].key)

    XCTAssertEqual(ReceiptPreferences.current(in: defaults).suggestedTipPercentages, [20, 22])
  }

  func testTipPercentagesIgnoreValueOutOfRange() {
    defaults.set(0, forKey: Settings.tipPercentages[1].key)

    XCTAssertEqual(ReceiptPreferences.current(in: defaults).suggestedTipPercentages, [18, 20, 22])
  }

  func testTipPercentagesIgnoreValueOfWrongType() {
    defaults.set("twenty", forKey: Settings.tipPercentages[1].key)

    XCTAssertEqual(ReceiptPreferences.current(in: defaults).suggestedTipPercentages, [18, 20, 22])
  }
}
