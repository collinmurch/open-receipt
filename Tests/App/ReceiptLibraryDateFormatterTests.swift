import Foundation
import Testing

@testable import SplitKit
@testable import open_receipt

struct ReceiptLibraryDateFormatterTests {
  private let english = Locale(identifier: "en_US")

  @Test func formatsReceiptDateWithYear() {
    #expect(
      ReceiptLibraryDateFormatter.formatted(localDate: "2026-08-10", locale: english)
        == "August 10, 2026")
  }

  @Test func formatsDateInSuppliedLocale() {
    #expect(
      ReceiptLibraryDateFormatter.formatted(
        localDate: "2026-08-10", locale: Locale(identifier: "fr_FR")) == "10 août 2026")
  }

  @Test func rejectsInvalidDate() {
    #expect(ReceiptLibraryDateFormatter.formatted(localDate: "2026-02-31") == nil)
  }

  @Test func dayTitleLeavesOutYear() {
    #expect(
      ReceiptLibraryDateFormatter.dayTitle(localDate: "2026-08-10", locale: english) == "Aug 10")
  }

  @Test func dayTitleIgnoresDeviceTimeZone() {
    #expect(
      ReceiptLibraryDateFormatter.dayTitle(localDate: "2026-08-01", locale: english) == "Aug 1")
  }

  @Test func formatsDateInLocaleCalendar() {
    let date = ReceiptLibraryDateFormatter.formatted(
      localDate: "2026-08-10", locale: Locale(identifier: "th_TH@calendar=buddhist"))

    #expect(date?.contains("2569") == true)
  }

  @Test func monthTitleOmitsYearWhenAsked() throws {
    #expect(
      try ReceiptLibraryDateFormatter.monthTitle(
        of: augustFirst(), in: ReceiptLocalDate.calendar, includesYear: false, locale: english)
        == "August")
  }

  @Test func monthTitleIncludesYearWhenAsked() throws {
    #expect(
      try ReceiptLibraryDateFormatter.monthTitle(
        of: augustFirst(), in: ReceiptLocalDate.calendar, includesYear: true, locale: english)
        == "August 2026")
  }

  private func augustFirst() throws -> Date {
    try #require(ReceiptLocalDate.date(from: "2026-08-01"))
  }
}
