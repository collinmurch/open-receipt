import Foundation
import Testing

@testable import SplitKit
@testable import open_receipt

struct SettingsTests {
  private let defaults = UserDefaults.isolated()

  @Test func currencyIsUSDWhenUnset() {
    #expect(Settings.defaultCurrency.value(in: defaults) == "USD")
  }

  @Test func currencyUsesStoredCode() {
    defaults.set("EUR", forKey: Settings.defaultCurrency.key)

    #expect(Settings.defaultCurrency.value(in: defaults) == "EUR")
  }

  @Test func currencyIgnoresInvalidStoredCode() {
    defaults.set("euro", forKey: Settings.defaultCurrency.key)

    #expect(Settings.defaultCurrency.value(in: defaults) == "USD")
  }

  @Test func splitMethodIsProportionalWhenUnset() {
    #expect(Settings.adjustmentSplitMethod.value(in: defaults) == .proportional)
  }

  @Test func splitMethodUsesStoredMethod() {
    defaults.set("even", forKey: Settings.adjustmentSplitMethod.key)

    #expect(Settings.adjustmentSplitMethod.value(in: defaults) == .even)
  }

  @Test func splitMethodIgnoresInvalidStoredMethod() {
    defaults.set("weighted", forKey: Settings.adjustmentSplitMethod.key)

    #expect(Settings.adjustmentSplitMethod.value(in: defaults) == .proportional)
  }

  @Test func tipBaseStartsBeforeTax() {
    #expect(Settings.tipBase.value(in: defaults) == .beforeTax)
  }

  @Test func tipBaseUsesStoredChoice() {
    defaults.set(TipBase.afterTax.rawValue, forKey: Settings.tipBase.key)

    #expect(Settings.tipBase.value(in: defaults) == .afterTax)
  }

  @Test func tipBaseIgnoresUnknownChoice() {
    defaults.set("withTip", forKey: Settings.tipBase.key)

    #expect(Settings.tipBase.value(in: defaults) == .beforeTax)
  }

  @Test func tipPercentagesStartAtInitialSuggestions() {
    #expect(ReceiptPreferences.current(in: defaults).suggestedTipPercentages == [18, 20, 22])
  }

  @Test func tipPercentagesUseStoredValue() {
    defaults.set(25, forKey: Settings.tipPercentages[2].key)

    #expect(ReceiptPreferences.current(in: defaults).suggestedTipPercentages == [18, 20, 25])
  }

  @Test func tipPercentagesAreSorted() {
    defaults.set(30, forKey: Settings.tipPercentages[0].key)

    #expect(ReceiptPreferences.current(in: defaults).suggestedTipPercentages == [20, 22, 30])
  }

  @Test func tipPercentagesDropRepeats() {
    defaults.set(20, forKey: Settings.tipPercentages[0].key)

    #expect(ReceiptPreferences.current(in: defaults).suggestedTipPercentages == [20, 22])
  }

  @Test func tipPercentagesIgnoreValueOutOfRange() {
    defaults.set(0, forKey: Settings.tipPercentages[1].key)

    #expect(ReceiptPreferences.current(in: defaults).suggestedTipPercentages == [18, 20, 22])
  }

  @Test func tipPercentagesIgnoreValueOfWrongType() {
    defaults.set("twenty", forKey: Settings.tipPercentages[1].key)

    #expect(ReceiptPreferences.current(in: defaults).suggestedTipPercentages == [18, 20, 22])
  }
}
