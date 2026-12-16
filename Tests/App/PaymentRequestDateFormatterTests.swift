import Foundation
import Testing

@testable import open_receipt

struct PaymentRequestDateFormatterTests {
  @Test func formatsWholeHourInCurrentWeekWithoutMinutes() throws {
    let calendar = testCalendar
    let now = try date(2026, 9, 18, 16, 0, calendar: calendar)
    let requestedAt = try date(2026, 9, 15, 13, 0, calendar: calendar)

    #expect(
      PaymentRequestDateFormatter.formatted(
        requestedAt,
        relativeTo: now,
        calendar: calendar,
        locale: testLocale) == "Tuesday 1pm")
  }

  @Test func formatsMinutesInCurrentWeek() throws {
    let calendar = testCalendar
    let now = try date(2026, 9, 18, 16, 0, calendar: calendar)
    let requestedAt = try date(2026, 9, 15, 13, 30, calendar: calendar)

    #expect(
      PaymentRequestDateFormatter.formatted(
        requestedAt,
        relativeTo: now,
        calendar: calendar,
        locale: testLocale) == "Tuesday 1:30pm")
  }

  @Test func formatsTodayWithTime() throws {
    let calendar = testCalendar
    let now = try date(2026, 9, 18, 16, 0, calendar: calendar)
    let requestedAt = try date(2026, 9, 18, 13, 30, calendar: calendar)

    #expect(
      PaymentRequestDateFormatter.formatted(
        requestedAt,
        relativeTo: now,
        calendar: calendar,
        locale: testLocale) == "today 1:30pm")
  }

  @Test func formatsYesterdayWithTime() throws {
    let calendar = testCalendar
    let now = try date(2026, 9, 18, 16, 0, calendar: calendar)
    let requestedAt = try date(2026, 9, 17, 13, 0, calendar: calendar)

    #expect(
      PaymentRequestDateFormatter.formatted(
        requestedAt,
        relativeTo: now,
        calendar: calendar,
        locale: testLocale) == "yesterday 1pm")
  }

  @Test func formatsYesterdayInPreviousWeek() throws {
    let calendar = testCalendar
    let now = try date(2026, 9, 20, 9, 0, calendar: calendar)
    let requestedAt = try date(2026, 9, 19, 22, 0, calendar: calendar)

    #expect(
      PaymentRequestDateFormatter.formatted(
        requestedAt,
        relativeTo: now,
        calendar: calendar,
        locale: testLocale) == "yesterday 10pm")
  }

  @Test func formatsDateOutsideCurrentWeek() throws {
    let calendar = testCalendar
    let now = try date(2026, 9, 18, 16, 0, calendar: calendar)
    let requestedAt = try date(2026, 9, 8, 13, 0, calendar: calendar)

    #expect(
      PaymentRequestDateFormatter.formatted(
        requestedAt,
        relativeTo: now,
        calendar: calendar,
        locale: testLocale) == "Sep 8")
  }

  @Test func includesYearOutsideCurrentYear() throws {
    let calendar = testCalendar
    let now = try date(2026, 9, 18, 16, 0, calendar: calendar)
    let requestedAt = try date(2025, 12, 8, 13, 0, calendar: calendar)

    #expect(
      PaymentRequestDateFormatter.formatted(
        requestedAt,
        relativeTo: now,
        calendar: calendar,
        locale: testLocale) == "Dec 8, 2025")
  }

  private var testCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = testLocale
    calendar.timeZone = .gmt
    calendar.firstWeekday = 1
    return calendar
  }

  private var testLocale: Locale {
    Locale(identifier: "en_US")
  }

  private func date(
    _ year: Int,
    _ month: Int,
    _ day: Int,
    _ hour: Int,
    _ minute: Int,
    calendar: Calendar
  ) throws -> Date {
    try #require(
      calendar.date(
        from: DateComponents(
          year: year,
          month: month,
          day: day,
          hour: hour,
          minute: minute)))
  }
}
