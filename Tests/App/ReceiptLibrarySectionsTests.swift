import Foundation
import Testing

@testable import SplitKit
@testable import open_receipt

struct ReceiptLibrarySectionsTests {
  private let calendar = ReceiptLocalDate.calendar

  private let now = Date(timeIntervalSince1970: 1_790_000_000)

  @Test func groupsReceiptsByPrintedMonth() {
    let sections = ReceiptLibrarySections.grouped(
      [receipt(localDate: "2026-08-10"), receipt(localDate: "2026-07-02")],
      now: now, calendar: calendar)

    #expect(sections.map(\.id) == ["2026-08-01", "2026-07-01"])
  }

  @Test func ordersSectionsNewestFirstRegardlessOfInputOrder() {
    let sections = ReceiptLibrarySections.grouped(
      [receipt(localDate: "2026-06-01"), receipt(localDate: "2026-09-01")],
      now: now, calendar: calendar)

    #expect(sections.map(\.id) == ["2026-09-01", "2026-06-01"])
  }

  @Test func ordersReceiptsWithinMonthByDayDescending() {
    let early = receipt(localDate: "2026-08-02")
    let late = receipt(localDate: "2026-08-20")

    let sections = ReceiptLibrarySections.grouped([early, late], now: now, calendar: calendar)

    #expect(sections.first?.receipts.map(\.id) == [late.id, early.id])
  }

  @Test func fallsBackToCaptureDateWithoutPrintedDate() {
    let captured = calendar.date(from: DateComponents(year: 2026, month: 5, day: 14)) ?? now

    let sections = ReceiptLibrarySections.grouped(
      [receipt(localDate: nil, capturedAt: captured)], now: now, calendar: calendar)

    #expect(sections.map(\.id) == ["2026-05-01"])
  }

  @Test func fallsBackToCaptureDateForInvalidPrintedDate() {
    let captured = calendar.date(from: DateComponents(year: 2026, month: 3, day: 4)) ?? now

    let sections = ReceiptLibrarySections.grouped(
      [receipt(localDate: "2026-02-31", capturedAt: captured)], now: now, calendar: calendar)

    #expect(sections.map(\.id) == ["2026-03-01"])
  }

  @Test func titlesCurrentYearWithMonthOnly() {
    let sections = ReceiptLibrarySections.grouped(
      [receipt(localDate: "2026-08-10")], now: now, calendar: calendar)

    #expect(sections.first?.title == "August")
  }

  @Test func titlesPastYearWithYear() {
    let sections = ReceiptLibrarySections.grouped(
      [receipt(localDate: "2025-08-10")], now: now, calendar: calendar)

    #expect(sections.first?.title == "August 2025")
  }

  @Test func groupsAndTitlesMonthsInBuddhistCalendar() {
    var buddhist = Calendar(identifier: .buddhist)
    buddhist.timeZone = .gmt

    let sections = ReceiptLibrarySections.grouped(
      [receipt(localDate: "2025-08-10")], now: now, calendar: buddhist)

    #expect(sections.map(\.id) == ["2025-08-01"])
    #expect(sections.first?.title.contains("2568") == true)
  }

  @Test func groupsByMonthsOfIslamicCalendar() {
    var islamic = Calendar(identifier: .islamicUmmAlQura)
    islamic.timeZone = .gmt

    // Both days fall in the same Gregorian month but in different Islamic months.
    let sections = ReceiptLibrarySections.grouped(
      [receipt(localDate: "2026-08-02"), receipt(localDate: "2026-08-28")],
      now: now, calendar: islamic)

    #expect(sections.count == 2)
  }

  @Test func captureDayUsesCalendarTimeZone() {
    var newYork = Calendar(identifier: .gregorian)
    newYork.timeZone = TimeZone(identifier: "America/New_York")!
    // 2026-06-01 02:00 UTC is still May 31 in New York.
    let captured = Date(timeIntervalSince1970: 1_780_279_200)

    let sections = ReceiptLibrarySections.grouped(
      [receipt(localDate: nil, capturedAt: captured)], now: now, calendar: newYork)

    #expect(sections.map(\.id) == ["2026-05-01"])
  }

  @Test func returnsNoSectionsForNoReceipts() {
    #expect(ReceiptLibrarySections.grouped([], now: now, calendar: calendar) == [])
  }

  @Test func filteredKeepsMatchingReceiptsInOrder() {
    let early = receipt(localDate: "2026-08-02")
    let late = receipt(localDate: "2026-08-20")
    let sections = ReceiptLibrarySections.grouped([early, late], now: now, calendar: calendar)

    let filtered = ReceiptLibrarySections.filtered(sections) { _ in true }

    #expect(filtered == sections)
  }

  @Test func filteredDropsEmptySections() {
    let august = receipt(localDate: "2026-08-10")
    let july = receipt(localDate: "2026-07-02")
    let sections = ReceiptLibrarySections.grouped([august, july], now: now, calendar: calendar)

    let filtered = ReceiptLibrarySections.filtered(sections) { $0.id == july.id }

    #expect(filtered.map(\.id) == ["2026-07-01"])
    #expect(filtered.first?.receipts.map(\.id) == [july.id])
  }

  @Test func filteredKeepsSectionTitle() {
    let sections = ReceiptLibrarySections.grouped(
      [receipt(localDate: "2025-08-10")], now: now, calendar: calendar)

    let filtered = ReceiptLibrarySections.filtered(sections) { _ in true }

    #expect(filtered.first?.title == "August 2025")
  }

  private func receipt(localDate: String?, capturedAt: Date? = nil) -> ReceiptSummary {
    .fixture(localDate: localDate, capturedAt: capturedAt ?? now)
  }
}
