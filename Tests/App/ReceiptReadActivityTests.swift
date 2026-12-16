import ReceiptKit
import Testing

@testable import SplitKit
@testable import open_receipt

@MainActor
struct ReceiptReadActivityTests {
  @Test func userStartedReadContinuesInBackground() async {
    let log = ActivityLog()
    let center = ReceiptRecognitionCenter.testing(activity: log.client)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    #expect(log.continuesInBackground == [true])
  }

  @Test func automaticReadDoesNotContinueInBackground() async {
    let log = ActivityLog()
    let center = ReceiptRecognitionCenter.testing(activity: log.client)

    _ = await center.recognize(ReceiptScan(pages: []), isUserInitiated: false).outcome

    #expect(log.continuesInBackground == [false])
  }

  @Test func readReportsEachItemCount() async {
    let log = ActivityLog()
    let center = ReceiptRecognitionCenter.testing(activity: log.client)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    #expect(log.itemCounts.last == 3)
  }

  @Test func recognizedReadEndsAsSucceeded() async {
    let log = ActivityLog()
    let center = ReceiptRecognitionCenter.testing(activity: log.client)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    #expect(log.endings == [true])
  }

  @Test func failedReadEndsAsFailed() async {
    let log = ActivityLog()
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: ReceiptParsingClient { _ in throw ReceiptParserError.serviceUnavailable },
      activity: log.client)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    #expect(log.endings == [false])
  }

  @Test func expiredActivityStopsTheRead() async {
    let log = ActivityLog()
    let reading = Signal()
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: ReceiptParsingClient { _ in
        reading.send()
        try await Task.sleep(for: .seconds(60))
        return ParsedReceipt()
      },
      activity: log.client)
    let recognition = center.recognize(ReceiptScan(pages: []))
    await reading.wait()

    log.expire()
    let outcome = await recognition.outcome

    guard case .cancelled = outcome else {
      Issue.record("Expected the read to stop")
      return
    }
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
