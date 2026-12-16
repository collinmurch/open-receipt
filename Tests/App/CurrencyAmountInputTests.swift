import Foundation
import ReceiptKit
import Testing

@testable import SplitKit
@testable import open_receipt

struct CurrencyAmountInputTests {
  @Test func typingDigitShiftsIntoCents() {
    #expect(edit("$1.23", to: "$1.234") == 12.34)
  }

  @Test func deletingLastDigitShiftsOutOfCents() {
    #expect(edit("$12.34", to: "$12.3") == 1.23)
  }

  @Test func deletingRepeatedlyReachesZero() {
    var text = "$1.23"
    for _ in 0..<5 {
      text = CurrencyAmountInput.text(
        for: edit(text, to: String(text.dropLast()))!, currencyCode: "USD")
    }

    #expect(text == CurrencyAmountInput.text(for: 0, currencyCode: "USD"))
  }

  @Test func typingFromZeroBuildsAmount() {
    var text = CurrencyAmountInput.text(for: 0, currencyCode: "USD")
    for digit in ["4", "5", "6", "7"] {
      text = CurrencyAmountInput.text(for: edit(text, to: text + digit)!, currencyCode: "USD")
    }

    #expect(text == CurrencyAmountInput.text(for: 45.67, currencyCode: "USD"))
  }

  @Test func deletingTrailingSymbolRemovesLastDigit() {
    #expect(edit("12,34 €", to: "12,34 ", currencyCode: "EUR") == 1.23)
  }

  @Test func shownAmountIgnoresGroupingSeparators() {
    let amount = CurrencyAmountInput.amount(in: "$1,234.56", currencyCode: "USD")

    #expect(amount == 1_234.56)
  }

  @Test func shownAmountReadsSign() {
    let amount = CurrencyAmountInput.amount(in: "-$3.50", currencyCode: "USD")

    #expect(amount == -3.5)
  }

  @Test func shownAmountOfOverlongTextIsNone() {
    let amount = CurrencyAmountInput.amount(
      in: String(repeating: "9", count: 40), currencyCode: "USD")

    #expect(amount == nil)
  }

  @Test func negativeSignIsPreserved() {
    #expect(edit("-$3.00", to: "-$3.001", isNegative: true) == -30.01)
  }

  @Test func zeroFractionCurrencyUsesWholeUnits() {
    #expect(ReceiptCurrency.fractionDigits("JPY") == 0)
    #expect(edit("¥12", to: "¥123", currencyCode: "JPY") == 123)
  }

  @Test func pastedAmountIsParsed() {
    #expect(edit("$0.00", to: "$0.00$19.99") == 19.99)
  }

  @Test func digitsAddedTogetherAreKeystrokes() {
    #expect(edit("$0.24", to: "$0.2450") == 24.50)
  }

  @Test func typingOverSelectedAmountStartsFresh() {
    #expect(edit("$12.34", to: "5", replacingAll: true) == 0.05)
  }

  @Test func deletingSelectedAmountReachesZero() {
    #expect(edit("$12.34", to: "", replacingAll: true) == 0)
  }

  @Test func pastingOverSelectedAmountReplacesIt() {
    #expect(edit("$12.34", to: "$8.99", replacingAll: true) == 8.99)
  }

  @Test func pastingShorterAmountOverSelectedAmountReplacesIt() {
    #expect(edit("$12.34", to: "$12", replacingAll: true) == 12)
  }

  @Test func pastingAmountStartingWithSelectedAmountReplacesIt() {
    #expect(edit("¥1", to: "¥1,500", replacingAll: true, currencyCode: "JPY") == 1_500)
  }

  @Test func pastingLongerAmountOverSelectedAmountReplacesIt() {
    #expect(edit("¥1", to: "¥100", replacingAll: true, currencyCode: "JPY") == 100)
  }

  @Test func typingOneDigitOverSelectedSingleDigitEntersIt() {
    #expect(edit("¥1", to: "7", replacingAll: true, currencyCode: "JPY") == 7)
  }

  @Test func overlongInputKeepsPreviousAmount() {
    let amount = edit("$1,234,567,890.12", to: "$1,234,567,890.123")

    #expect(amount == 1_234_567_890.12)
  }

  @Test func overlongPasteKeepsPreviousAmount() {
    #expect(edit("$1.23", to: "15551234567", replacingAll: true) == 1.23)
  }

  @Test func pasteCountsFractionDigitsTowardLimit() {
    #expect(edit("$1.23", to: "99999999999", replacingAll: true) == 1.23)
  }

  @Test func pasteWithinLimitIsEntered() {
    let amount = edit("$1.23", to: "9999999999.99", replacingAll: true)

    #expect(amount == 9_999_999_999.99)
  }

  @Test func typingOverNegativeAmountKeepsItNegative() {
    let amount = edit("-$5.00", to: "7", replacingAll: true, isNegative: true)

    #expect(amount == -0.07)
  }

  @Test func deletingFromNegativeAmountKeepsItNegative() {
    #expect(edit("-$5.00", to: "-$5.0", isNegative: true) == -0.5)
  }

  @Test func typingAfterDeletingNegativeToZeroKeepsItNegative() {
    let zero = CurrencyAmountInput.text(for: 0, currencyCode: "USD")

    #expect(edit(zero, to: zero + "7", isNegative: true) == -0.07)
  }

  @Test func pastingWholeAmountKeepsItsScale() {
    #expect(edit("$0.00", to: "$12", replacingAll: true) == 12)
  }

  @Test func pastingOneFractionDigitKeepsItsScale() {
    #expect(edit("$0.00", to: "12.5", replacingAll: true) == 12.5)
  }

  @Test func pastingGroupedAmountIsParsed() {
    #expect(edit("$0.00", to: "$1,234.56", replacingAll: true) == 1_234.56)
  }

  @Test func pastingUsesLocaleDecimalSeparator() {
    let amount = edit(
      "0,00 €", to: "1.234,56", replacingAll: true, currencyCode: "EUR",
      locale: Locale(identifier: "de_DE"))

    #expect(amount == 1_234.56)
  }

  @Test func pastingNegativeAmountIsNegative() {
    #expect(edit("$0.00", to: "-3.50", replacingAll: true) == -3.5)
  }

  @Test func pastingTrailingMinusIsNegative() {
    #expect(edit("$0.00", to: "3.50-", replacingAll: true) == -3.5)
  }

  @Test func pastingDashBetweenDigitsIsNotNegative() {
    #expect(edit("$0.00", to: "12-50", replacingAll: true) == 1_250)
  }

  @Test func pastingPositiveAmountOverNegativeReplacesSign() {
    let amount = edit("-$5.00", to: "$3.50", replacingAll: true, isNegative: true)

    #expect(amount == 3.5)
  }

  @Test func pastingExtraFractionDigitsRounds() {
    #expect(edit("$0.00", to: "8.5266", replacingAll: true) == 8.53)
  }

  @Test func pastingHalfCentRoundsAwayFromZero() {
    #expect(edit("$0.00", to: "1.005", replacingAll: true) == 1.01)
  }

  @Test func pastingTextWithoutDigitsKeepsAmount() {
    #expect(edit("$1.23", to: "$1.23abc") == 1.23)
  }

  @Test func switchingCurrencyIsNotAnEdit() {
    let amount = CurrencyAmountInput.amount(
      replacing: CurrencyAmountInput.text(for: 12.34, currencyCode: "USD"),
      with: CurrencyAmountInput.text(for: 12.34, currencyCode: "JPY"), replacingAll: false,
      value: 12.34, isNegative: false, currencyCode: "JPY")

    #expect(amount == nil)
  }

  @Test func showingValueWithExtraDecimalsIsNotAnEdit() {
    let amount = CurrencyAmountInput.amount(
      replacing: "", with: CurrencyAmountInput.text(for: 8.5266, currencyCode: "USD"),
      replacingAll: false, value: 8.5266, isNegative: false, currencyCode: "USD")

    #expect(amount == nil)
  }

  @Test func typingIsAnEdit() {
    let shown = CurrencyAmountInput.text(for: 1.23, currencyCode: "USD")

    let amount = CurrencyAmountInput.amount(
      replacing: shown, with: shown + "4", replacingAll: false, value: 1.23, isNegative: false,
      currencyCode: "USD")

    #expect(amount == 12.34)
  }

  private func edit(
    _ oldText: String,
    to newText: String,
    replacingAll: Bool = false,
    isNegative: Bool = false,
    currencyCode: String = "USD",
    locale: Locale = Locale(identifier: "en_US")
  ) -> Money? {
    let value = CurrencyAmountInput.amount(in: oldText, currencyCode: currencyCode) ?? 0
    return CurrencyAmountInput.amount(
      replacing: oldText, with: newText, replacingAll: replacingAll, value: value,
      isNegative: isNegative, currencyCode: currencyCode, locale: locale)
  }
}
