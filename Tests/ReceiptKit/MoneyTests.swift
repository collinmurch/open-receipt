import Foundation
import Testing

@testable import ReceiptKit

struct MoneyTests {
  @Test func floatLiteralIsTheWrittenDecimal() {
    let amount: Money = 0.1

    #expect(amount.decimal == Decimal(string: "0.1"))
  }

  @Test func addsExactly() {
    let amount: Money = 0.1 + 0.2

    #expect(amount == 0.3)
  }

  @Test func readsDoubleAtFifteenSignificantDigits() {
    #expect(Money(0.1 + 0.2 as Double) == 0.3)
    #expect(Money(1.005 * 100 as Double) == 100.5)
  }

  @Test func rejectsDoublesThatArentAmounts() {
    #expect(Money(Double.nan) == nil)
    #expect(Money(Double.infinity) == nil)
  }

  @Test func rejectsDoublesTooLargeToHold() {
    #expect(Money(1e300 as Double) == nil)
    #expect(Money("1e300") == nil)
  }

  @Test func readsVeryLargeAndSmallDoubles() {
    #expect(Money(1e20 as Double)?.description == "100000000000000000000")
    #expect(Money(1e-5 as Double)?.description == "0.00001")
  }

  @Test func readsPlainAndExponentNotation() {
    #expect(Money("12.34") == 12.34)
    #expect(Money("-3.25e-05")?.description == "-0.0000325")
    #expect(Money(".5") == 0.5)
    #expect(Money("7.") == 7)
  }

  @Test func rejectsTextThatIsntADecimal() {
    #expect(Money("") == nil)
    #expect(Money("12abc") == nil)
    #expect(Money("nan") == nil)
    #expect(Money("inf") == nil)
    #expect(Money("0x10") == nil)
    #expect(Money("1,5") == nil)
  }

  @Test func writesPlainNotation() {
    #expect((12.5 as Money).description == "12.5")
    #expect((-0.00001 as Money).description == "-0.00001")
    #expect((0 as Money).description == "0")
  }

  @Test func equalAmountsWrittenDifferentlyAreEqualAndHashAlike() {
    let short = Money("12.5")
    let long = Money("12.50")

    #expect(short == long)
    #expect(short?.hashValue == long?.hashValue)
  }

  @Test func roundsHalvesAwayFromZero() {
    #expect((1.005 as Money).rounded(places: 2) == 1.01)
    #expect((-1.005 as Money).rounded(places: 2) == -1.01)
    #expect((2.5 as Money).rounded(places: 0) == 3)
  }

  @Test func countsUnits() {
    #expect((12.34 as Money).units(places: 2) == 1234)
    #expect((-0.1 as Money).units(places: 2) == -10)
    #expect((1.005 as Money).units(places: 2) == 101)
    #expect((1234 as Money).units(places: 0) == 1234)
  }

  @Test func unitsTooManyToCountAreNil() {
    #expect((1e30 as Money).units(places: 2) == nil)
  }

  @Test func makesAmountFromUnits() {
    #expect(Money(units: 125, places: 2) == 1.25)
    #expect(Money(units: -5, places: 3) == -0.005)
    #expect(Money(units: 1234, places: 0) == 1234)
  }

  @Test func scalesWithoutRounding() {
    #expect((10 as Money) * 0.15 == 1.5)
    #expect((19.99 as Money) * 0.18 == 3.5982)
    #expect((1 as Money) / 4 == 0.25)
  }

  @Test func scalesToZeroByAFactorThatIsntFinite() {
    #expect((10 as Money) * .nan == 0)
  }

  @Test func findsTheFractionOfAWhole() {
    #expect((1 as Money).fraction(of: 4) == 0.25)
  }

  @Test func formatsAsCurrency() {
    let amount: Money = 1234.5

    #expect(
      amount.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US"))) == "$1,234.50")
  }

  @Test func decodesNumbersDigitForDigit() throws {
    let amounts = try JSONDecoder().decode([Money].self, from: Data("[0.1, 12.34, -5]".utf8))

    #expect(amounts == [0.1, 12.34, -5])
  }

  @Test func encodesAsTheNumberItIs() throws {
    let amounts: [Money] = [0.1, 12.34]

    let data = try JSONEncoder().encode(amounts)

    #expect(String(decoding: data, as: UTF8.self) == "[0.1,12.34]")
  }

  @Test func negativeZeroIsZero() {
    #expect(Money(-0.0 as Double) == 0)
    #expect(Money("-0") == 0)
    #expect(Money("-0.00") == 0)
    #expect(Money("-0")?.description == "0")
  }
}
