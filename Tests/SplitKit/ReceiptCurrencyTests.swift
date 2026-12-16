import ReceiptKit
import Testing

@testable import SplitKit

struct ReceiptCurrencyTests {
  @Test func displayCodeKeepsValidCode() {
    #expect(ReceiptCurrency.displayCode("GBP", fallback: "EUR") == "GBP")
  }

  @Test func displayCodeUsesFallbackForMissingCode() {
    #expect(ReceiptCurrency.displayCode(nil, fallback: "EUR") == "EUR")
  }

  @Test func displayCodeUsesFallbackForIncompleteCode() {
    #expect(ReceiptCurrency.displayCode("EU", fallback: "JPY") == "JPY")
  }

  @Test func minorUnitsRoundsHalfCentUp() {
    #expect(ReceiptCurrency.minorUnits(1.005, code: "USD") == 101)
  }

  @Test func minorUnitsRoundsNegativeHalfCentAwayFromZero() {
    #expect(ReceiptCurrency.minorUnits(-1.005, code: "USD") == -101)
  }

  @Test func minorUnitsRoundsHalfYenUp() {
    #expect(ReceiptCurrency.minorUnits(2.5, code: "JPY") == 3)
  }

  @Test func minorUnitsRoundsHalfFilsUp() {
    #expect(ReceiptCurrency.minorUnits(1.0005, code: "KWD") == 1_001)
  }

  @Test func minorUnitsIgnoresFloatingPointErrorInSums() {
    #expect(ReceiptCurrency.minorUnits(0.1 + 0.2, code: "USD") == 30)
  }

  @Test func minorUnitsRoundsJustBelowHalfDown() {
    #expect(ReceiptCurrency.minorUnits(1.0049, code: "USD") == 100)
  }

  @Test func minorUnitsOfLargeAmount() {
    #expect(ReceiptCurrency.minorUnits(12_345_678.905, code: "USD") == 1_234_567_891)
  }

  @Test func minorUnitsOfUncountableAmountIsZero() {
    #expect(ReceiptCurrency.minorUnits(1e30, code: "USD") == 0)
  }

  @Test func roundedRoundsHalfCentUp() {
    #expect(ReceiptCurrency.rounded(2.675, code: "USD") == 2.68)
  }

  @Test func percentageOfAmountRoundsHalfCentUp() {
    let preset = AdjustmentPreset.percentage(15, of: 6.70, currencyCode: "USD")

    #expect(preset.amount == 1.01)
  }

  @Test func symbolsIncludeDollarSignForUSD() {
    #expect(ReceiptCurrency.symbols("USD").contains("$"))
  }

  @Test func symbolsIncludeEuroSign() {
    #expect(ReceiptCurrency.symbols("EUR").contains("€"))
  }

  @Test func symbolsIncludeNativeSign() {
    #expect(ReceiptCurrency.symbols("PLN").contains("zł"))
  }
}
