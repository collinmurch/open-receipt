import ReceiptKit
import Testing

@testable import SplitKit

struct TipBaseCaptionTests {
  @Test func captionSaysPercentageOfBase() {
    let caption = TipBaseCaption.text(
      tip: 8.94, base: 44.70, isAfterTax: false, currencyCode: "USD")

    #expect(caption == "20% of $44.70 before tax")
  }

  @Test func captionNamesAfterTaxBase() {
    let caption = TipBaseCaption.text(
      tip: 10, base: 50, isAfterTax: true, currencyCode: "USD")

    #expect(caption == "20% of $50.00 after tax")
  }

  @Test func captionShowsTenthsOfPercent() {
    let caption = TipBaseCaption.text(
      tip: 9.25, base: 50, isAfterTax: false, currencyCode: "USD")

    #expect(caption == "18.5% of $50.00 before tax")
  }

  @Test func captionNamesSavingsStillToComeOff() {
    let caption = TipBaseCaption.text(
      tip: 10, base: 50, isAfterTax: false, isAfterSavings: false, currencyCode: "USD")

    #expect(caption == "20% of $50.00 before tax and savings")
  }

  @Test func captionNamesSavingsAlreadyTakenOff() {
    let caption = TipBaseCaption.text(
      tip: 10, base: 50, isAfterTax: false, isAfterSavings: true, currencyCode: "USD")

    #expect(caption == "20% of $50.00 after savings, before tax")
  }

  @Test func captionNamesSavingsAfterTax() {
    let caption = TipBaseCaption.text(
      tip: 10, base: 50, isAfterTax: true, isAfterSavings: true, currencyCode: "USD")

    #expect(caption == "20% of $50.00 after tax and savings")
  }

  @Test func captionWithoutTaxOrSavingsNamesOnlyItsBase() {
    let caption = TipBaseCaption.text(
      tip: 10, base: 50, isAfterTax: nil, currencyCode: "USD")

    #expect(caption == "20% of $50.00")
  }

  @Test func captionWithoutTaxNamesOnlySavings() {
    let caption = TipBaseCaption.text(
      tip: 10, base: 50, isAfterTax: nil, isAfterSavings: false, currencyCode: "USD")

    #expect(caption == "20% of $50.00 before savings")
  }

  @Test func noCaptionWithoutTip() {
    #expect(TipBaseCaption.text(tip: 0, base: 50, isAfterTax: false, currencyCode: "USD") == nil)
  }
}
