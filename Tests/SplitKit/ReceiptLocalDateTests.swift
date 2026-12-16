import Foundation
import Testing

@testable import SplitKit

struct ReceiptLocalDateTests {
  @Test func readsDayInUTC() throws {
    let date = try #require(ReceiptLocalDate.date(from: "2026-08-11"))
    let components = ReceiptLocalDate.calendar.dateComponents(
      [.year, .month, .day, .hour], from: date)

    #expect(components.year == 2026)
    #expect(components.month == 8)
    #expect(components.day == 11)
    #expect(components.hour == 0)
  }

  @Test func readsUnpaddedDayWithWhitespace() {
    #expect(ReceiptLocalDate.date(from: " 2026-8-1 ") == ReceiptLocalDate.date(from: "2026-08-01"))
  }

  @Test func rejectsDayPastEndOfMonth() {
    #expect(ReceiptLocalDate.date(from: "2026-02-31") == nil)
  }

  @Test func rejectsMonthOutOfRange() {
    #expect(ReceiptLocalDate.date(from: "2026-13-01") == nil)
  }

  @Test func rejectsMalformedValue() {
    #expect(ReceiptLocalDate.date(from: "Aug 11, 2026") == nil)
  }

  @Test func writesZeroPaddedDay() throws {
    let date = try #require(
      ReceiptLocalDate.calendar.date(from: DateComponents(year: 2027, month: 2, day: 3)))

    #expect(ReceiptLocalDate.string(from: date) == "2027-02-03")
  }

  @Test func dayFollowsTimeZone() throws {
    let lateEvening = try #require(ISO8601DateFormatter().date(from: "2026-03-01T03:00:00Z"))
    let losAngeles = try #require(TimeZone(identifier: "America/Los_Angeles"))

    #expect(
      ReceiptLocalDate.day(of: lateEvening, in: losAngeles)
        == ReceiptLocalDate.date(from: "2026-02-28"))
  }

  @Test func dayIsStartOfDayInUTC() throws {
    let afternoon = try #require(ISO8601DateFormatter().date(from: "2026-08-11T15:30:00Z"))

    #expect(
      ReceiptLocalDate.day(of: afternoon, in: .gmt) == ReceiptLocalDate.date(from: "2026-08-11"))
  }
}
