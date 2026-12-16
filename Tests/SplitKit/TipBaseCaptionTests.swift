import ReceiptKit
import XCTest

@testable import SplitKit

final class TipBaseCaptionTests: XCTestCase {
  func testCaptionSaysPercentageOfBase() {
    let caption = TipBaseCaption.text(
      tip: 8.94, base: 44.70, isAfterTax: false, currencyCode: "USD")

    XCTAssertEqual(caption, "20% of $44.70 before tax")
  }

  func testCaptionNamesAfterTaxBase() {
    let caption = TipBaseCaption.text(
      tip: 10, base: 50, isAfterTax: true, currencyCode: "USD")

    XCTAssertEqual(caption, "20% of $50.00 after tax")
  }

  func testCaptionShowsTenthsOfPercent() {
    let caption = TipBaseCaption.text(
      tip: 9.25, base: 50, isAfterTax: false, currencyCode: "USD")

    XCTAssertEqual(caption, "18.5% of $50.00 before tax")
  }

  func testCaptionNamesSavingsStillToComeOff() {
    let caption = TipBaseCaption.text(
      tip: 10, base: 50, isAfterTax: false, isAfterSavings: false, currencyCode: "USD")

    XCTAssertEqual(caption, "20% of $50.00 before tax and savings")
  }

  func testCaptionNamesSavingsAlreadyTakenOff() {
    let caption = TipBaseCaption.text(
      tip: 10, base: 50, isAfterTax: false, isAfterSavings: true, currencyCode: "USD")

    XCTAssertEqual(caption, "20% of $50.00 after savings, before tax")
  }

  func testCaptionNamesSavingsAfterTax() {
    let caption = TipBaseCaption.text(
      tip: 10, base: 50, isAfterTax: true, isAfterSavings: true, currencyCode: "USD")

    XCTAssertEqual(caption, "20% of $50.00 after tax and savings")
  }

  func testCaptionWithoutTaxOrSavingsNamesOnlyItsBase() {
    let caption = TipBaseCaption.text(
      tip: 10, base: 50, isAfterTax: nil, currencyCode: "USD")

    XCTAssertEqual(caption, "20% of $50.00")
  }

  func testCaptionWithoutTaxNamesOnlySavings() {
    let caption = TipBaseCaption.text(
      tip: 10, base: 50, isAfterTax: nil, isAfterSavings: false, currencyCode: "USD")

    XCTAssertEqual(caption, "20% of $50.00 before savings")
  }

  func testNoCaptionWithoutTip() {
    XCTAssertNil(
      TipBaseCaption.text(tip: 0, base: 50, isAfterTax: false, currencyCode: "USD"))
  }
}
