import CoreGraphics
import Foundation
import Synchronization
import XCTest

@testable import ReceiptKit

// Generated content only decodes on macOS, so these run with the SPM tests.
#if os(macOS)
  import FoundationModels

  final class ReceiptParserReadTests: XCTestCase {
    func testReadsTheFinalResponse() async throws {
      let receipt = try await ReceiptParser.read(
        [try Self.page()],
        model: .replaying([try Self.content(Self.partial), try Self.content(Self.complete)]))

      XCTAssertEqual(receipt.merchantName, "Cafe")
      XCTAssertEqual(receipt.items.map(\.description), ["Tea", "Scone"])
      XCTAssertEqual(receipt.tax, 0.8)
      XCTAssertEqual(receipt.total, 10.8)
    }

    func testReportsItemsAsTheyAreWritten() async throws {
      let previews = Captured<[ReceiptParsePreview]>([])

      _ = try await ReceiptParser.read(
        [try Self.page()],
        model: .replaying([try Self.content(Self.partial), try Self.content(Self.complete)])
      ) { preview in
        previews.update { $0.append(preview) }
      }

      XCTAssertEqual(previews.value.map(\.items.count), [1, 2])
    }

    func testLastPreviewIsTheWholeReceiptWhenItCameTooSoon() async throws {
      let previews = Captured<[ReceiptParsePreview]>([])
      let unpriced = Self.complete.replacingOccurrences(of: "\"lineTotal\": 6", with: "\"x\": 0")

      _ = try await ReceiptParser.read(
        [try Self.page()],
        model: .replaying([try Self.content(unpriced), try Self.content(Self.complete)])
      ) { preview in
        previews.update { $0.append(preview) }
      }

      XCTAssertEqual(previews.value.last?.items.last?.lineTotal, 6)
    }

    func testNoPagesFailWithoutAskingTheModel() async throws {
      let asked = Captured(false)
      let model = ReceiptModel { _, _ in
        asked.update { $0 = true }
        return AsyncThrowingStream { $0.finish() }
      }

      await assertThrows(.emptyInput) { try await ReceiptParser.read([], model: model) }
      XCTAssertFalse(asked.value)
    }

    func testLargePagesAreScaledDownBeforeTheyAreSent() async throws {
      let sizes = Captured<[[Int]]>([])
      let model = ReceiptModel { pages, _ in
        sizes.update { $0 = pages.map { [$0.image.width, $0.image.height] } }
        return ReceiptModel.replaying([try! Self.content(Self.complete)]).respond(pages, .standard)
      }

      _ = try await ReceiptParser.read(
        [try Self.page(width: 400, height: 40), try Self.page(width: 80, height: 40)],
        model: model,
        configuration: ReceiptParserConfiguration(maxPixelDimension: 100))

      XCTAssertEqual(sizes.value, [[100, 10], [80, 40]])
    }

    func testStandardPagesAreScaledToTheModelsSize() {
      XCTAssertEqual(
        ReceiptParserConfiguration.standard.maxPixelDimension, ReceiptPage.maximumPixelDimension)
    }

    func testModelErrorsPassThrough() async throws {
      let model = ReceiptModel { _, _ in
        AsyncThrowingStream { $0.finish(throwing: ReceiptParserError.connectionUnavailable) }
      }

      await assertThrows(.connectionUnavailable) {
        try await ReceiptParser.read([try Self.page()], model: model)
      }
    }

    func testAModelThatWritesNothingIsInvalid() async throws {
      await assertThrows(.invalidResponse("The model returned no content.")) {
        try await ReceiptParser.read([try Self.page()], model: .replaying([]))
      }
    }

    func testAnUnfinishedFinalResponseIsInvalid() async throws {
      do {
        _ = try await ReceiptParser.read(
          [try Self.page()], model: .replaying([try Self.content(Self.partial)]))
        XCTFail("Expected an invalid response")
      } catch ReceiptParserError.invalidResponse {
      }
    }

    func testAModelThatNeverStartsTimesOut() async throws {
      await assertThrows(.timedOut) {
        try await ReceiptParser.read(
          [try Self.page()], model: Self.scripted([], thenHangs: true),
          limits: .init(firstResponse: .milliseconds(50), stall: .seconds(10), total: .seconds(10)))
      }
    }

    func testAModelThatStallsTimesOut() async throws {
      await assertThrows(.timedOut) {
        try await ReceiptParser.read(
          [try Self.page()], model: Self.scripted([Self.partial], thenHangs: true),
          limits: .init(firstResponse: .seconds(10), stall: .milliseconds(50), total: .seconds(10)))
      }
    }

    func testAModelThatNeverFinishesTimesOut() async throws {
      let model = ReceiptModel { _, _ in
        AsyncThrowingStream { continuation in
          let task = Task {
            while !Task.isCancelled {
              continuation.yield(try! Self.content(Self.partial))
              try? await Task.sleep(for: .milliseconds(5))
            }
          }
          continuation.onTermination = { _ in task.cancel() }
        }
      }

      await assertThrows(.timedOut) {
        try await ReceiptParser.read(
          [try Self.page()], model: model,
          limits: .init(
            firstResponse: .seconds(10), stall: .seconds(10), total: .milliseconds(100)))
      }
    }

    func testASteadyModelIsNotStoppedByTheStallLimit() async throws {
      let receipt = try await ReceiptParser.read(
        [try Self.page()],
        model: Self.scripted(Array(repeating: Self.partial, count: 6) + [Self.complete], every: 20),
        limits: .init(firstResponse: .seconds(10), stall: .milliseconds(80), total: .seconds(10)))

      XCTAssertEqual(receipt.total, 10.8)
    }

    func testATimeOutStopsTheModel() async throws {
      let stopped = Captured(false)
      let model = ReceiptModel { _, _ in
        AsyncThrowingStream { continuation in
          continuation.onTermination = { _ in stopped.update { $0 = true } }
        }
      }

      await assertThrows(.timedOut) {
        try await ReceiptParser.read(
          [try Self.page()], model: model,
          limits: .init(firstResponse: .milliseconds(20), stall: .seconds(1), total: .seconds(1)))
      }
      XCTAssertTrue(stopped.value)
    }

    func testCancellingAReadStopsTheModel() async throws {
      let stopped = Captured(false)
      let model = ReceiptModel { _, _ in
        AsyncThrowingStream { continuation in
          continuation.onTermination = { _ in stopped.update { $0 = true } }
        }
      }
      let page = try Self.page()

      let read = Task { try await ReceiptParser.read([page], model: model) }
      try await Task.sleep(for: .milliseconds(20))
      read.cancel()

      do {
        _ = try await read.value
        XCTFail("Expected the read to stop")
      } catch is CancellationError {
      }
      XCTAssertTrue(stopped.value)
    }

    func testReplayedRecordingDecodesLikeTheLiveResponse() async throws {
      let live = try Self.content(Self.complete)

      let receipt = try await ReceiptParser.read(
        [try Self.page()], model: .replaying([try GeneratedContent(json: live.jsonString)]))

      XCTAssertEqual(receipt.items.map(\.lineTotal), [4, 6])
    }

    private static let partial = """
      {"merchantName": "Cafe", "date": "", "subtotal": 10, "tip": 0, "savings": 0,
       "currency": "USD", "items": [{"description": "Tea", "quantity": 1, "lineTotal": 4}]}
      """

    private static let complete = """
      {"merchantName": "Cafe", "date": "", "subtotal": 10, "tip": 0, "savings": 0,
       "currency": "USD",
       "items": [{"description": "Tea", "quantity": 1, "lineTotal": 4},
                 {"description": "Scone", "quantity": 1, "lineTotal": 6}],
       "taxComponents": [{"label": "Tax", "amount": 0.8}], "total": 10.8}
      """

    private static func content(_ json: String) throws -> GeneratedContent {
      try GeneratedContent(json: json)
    }

    /// A model that writes `responses` `every` milliseconds apart, then finishes or never does.
    private static func scripted(
      _ responses: [String],
      every milliseconds: Int = 0,
      thenHangs: Bool = false
    ) -> ReceiptModel {
      ReceiptModel { _, _ in
        AsyncThrowingStream { continuation in
          let task = Task {
            for response in responses {
              try? await Task.sleep(for: .milliseconds(milliseconds))
              continuation.yield(try! GeneratedContent(json: response))
            }
            if thenHangs { try? await Task.sleep(for: .seconds(60)) }
            continuation.finish()
          }
          continuation.onTermination = { _ in task.cancel() }
        }
      }
    }

    private func assertThrows(
      _ expected: ReceiptParserError,
      file: StaticString = #filePath,
      line: UInt = #line,
      _ body: () async throws -> ParsedReceipt
    ) async {
      do {
        _ = try await body()
        XCTFail("Expected \(expected)", file: file, line: line)
      } catch {
        XCTAssertEqual(error as? ReceiptParserError, expected, file: file, line: line)
      }
    }

    private static func page(width: Int = 4, height: Int = 4) throws -> ReceiptPage {
      let context = try XCTUnwrap(
        CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
      return ReceiptPage(image: try XCTUnwrap(context.makeImage()))
    }
  }

  /// A value a model closure can record into while the test reads it.
  private final class Captured<Value: Sendable>: Sendable {
    private let storage: Mutex<Value>

    init(_ value: Value) {
      storage = Mutex(value)
    }

    var value: Value { storage.withLock { $0 } }

    func update(_ change: (inout Value) -> Void) {
      storage.withLock { change(&$0) }
    }
  }
#endif
