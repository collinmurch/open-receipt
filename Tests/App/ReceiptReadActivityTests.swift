import ReceiptKit
import XCTest

@testable import SplitKit
@testable import open_receipt

@MainActor
final class ReceiptReadActivityTests: XCTestCase {
  func testUserStartedReadContinuesInBackground() async {
    let log = ActivityLog()
    let center = ReceiptRecognitionCenter.testing(activity: log.client)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    XCTAssertEqual(log.continuesInBackground, [true])
  }

  func testAutomaticReadDoesNotContinueInBackground() async {
    let log = ActivityLog()
    let center = ReceiptRecognitionCenter.testing(activity: log.client)

    _ = await center.recognize(ReceiptScan(pages: []), isUserInitiated: false).outcome

    XCTAssertEqual(log.continuesInBackground, [false])
  }

  func testReadReportsEachItemCount() async {
    let log = ActivityLog()
    let center = ReceiptRecognitionCenter.testing(activity: log.client)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    XCTAssertEqual(log.itemCounts.last, 3)
  }

  func testRecognizedReadEndsAsSucceeded() async {
    let log = ActivityLog()
    let center = ReceiptRecognitionCenter.testing(activity: log.client)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    XCTAssertEqual(log.endings, [true])
  }

  func testFailedReadEndsAsFailed() async {
    let log = ActivityLog()
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: ReceiptParsingClient { _ in throw ReceiptParserError.serviceUnavailable },
      activity: log.client)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    XCTAssertEqual(log.endings, [false])
  }

  func testExpiredActivityStopsTheRead() async {
    let log = ActivityLog()
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: ReceiptParsingClient { _ in
        try await Task.sleep(for: .seconds(60))
        return ParsedReceipt()
      },
      activity: log.client)

    let recognition = center.recognize(ReceiptScan(pages: []))
    for _ in 0..<1000 where log.continuesInBackground.isEmpty { await Task.yield() }
    log.expire()
    let outcome = await recognition.outcome

    guard case .cancelled = outcome else { return XCTFail("Expected the read to stop") }
  }
}

/// Records what a recognition center asks of its read activity.
@MainActor
private final class ActivityLog {
  private(set) var continuesInBackground: [Bool] = []
  private(set) var itemCounts: [Int] = []
  private(set) var endings: [Bool] = []
  private var onExpiration: (@MainActor @Sendable () -> Void)?

  var client: ReceiptReadActivityClient {
    ReceiptReadActivityClient { continuesInBackground, onExpiration in
      self.continuesInBackground.append(continuesInBackground)
      self.onExpiration = onExpiration
      return ReceiptReadActivityClient.Activity(
        reportProgress: { self.itemCounts.append($0) },
        end: { self.endings.append($0) })
    }
  }

  func expire() {
    onExpiration?()
  }
}
