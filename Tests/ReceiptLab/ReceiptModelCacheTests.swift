import CoreGraphics
import Foundation
import FoundationModels
import ImageIO
import ReceiptKit
import Synchronization
import XCTest

@testable import ReceiptLab

final class ReceiptModelCacheTests: XCTestCase {
  func testIdenticalPagesHaveIdenticalCacheKeys() throws {
    let page = try makePage(gray: 255)

    XCTAssertEqual(
      try ReceiptModelCache.cacheKey(for: [page]),
      try ReceiptModelCache.cacheKey(for: [page]))
  }

  func testConfigurationVariantInvalidatesCacheKey() throws {
    let page = try makePage(gray: 255)

    XCTAssertNotEqual(
      try ReceiptModelCache.cacheKey(for: [page]),
      try ReceiptModelCache.cacheKey(
        for: [page], configuration: .init(reasoningLevel: .light)))
  }

  func testPixelLimitsHaveDistinctCacheKeys() throws {
    let page = try makePage(gray: 255)

    XCTAssertNotEqual(
      try ReceiptModelCache.cacheKey(for: [page], configuration: .init(maxPixelDimension: 1024)),
      try ReceiptModelCache.cacheKey(for: [page], configuration: .init(maxPixelDimension: 2048)))
  }

  func testImageChangeInvalidatesCacheKey() throws {
    XCTAssertNotEqual(
      try ReceiptModelCache.cacheKey(for: [makePage(gray: 255)]),
      try ReceiptModelCache.cacheKey(for: [makePage(gray: 0)]))
  }

  func testOrientationChangeInvalidatesCacheKey() throws {
    let image = try makeImage(gray: 255)

    XCTAssertNotEqual(
      try ReceiptModelCache.cacheKey(for: [makePage(image: image, orientation: .up)]),
      try ReceiptModelCache.cacheKey(for: [makePage(image: image, orientation: .right)]))
  }

  func testPageOrderChangesCacheKey() throws {
    let white = try makePage(gray: 255)
    let black = try makePage(gray: 0)

    XCTAssertNotEqual(
      try ReceiptModelCache.cacheKey(for: [white, black]),
      try ReceiptModelCache.cacheKey(for: [black, white]))
  }

  func testCachedRunReplaysWithoutCallingTheModel() async throws {
    let directory = makeCacheDirectory()
    let page = try makePage(gray: 255)
    _ = try await responses(
      from: ReceiptModelCache.model(wrapping: recorded, in: directory, cachedOnly: false),
      pages: [page])

    let replayed = try await responses(
      from: ReceiptModelCache.model(wrapping: unreachable, in: directory, cachedOnly: true),
      pages: [page])

    let expected = try await responses(from: recorded, pages: [page])
    XCTAssertEqual(replayed, expected)
  }

  func testReplayReportsHowLongTheLiveReadTook() async throws {
    let directory = makeCacheDirectory()
    let page = try makePage(gray: 255)
    _ = try await responses(
      from: ReceiptModelCache.model(wrapping: recorded, in: directory, cachedOnly: false),
      pages: [page])
    let reported = Mutex<Double?>(nil)

    _ = try await responses(
      from: ReceiptModelCache.model(
        wrapping: unreachable, in: directory, cachedOnly: true,
        onReplay: { seconds in reported.withLock { $0 = seconds } }),
      pages: [page])

    XCTAssertNotNil(reported.withLock { $0 })
  }

  func testRecordingMadeBeforeTimingHasNoDuration() throws {
    let recording = try JSONDecoder().decode(
      ReceiptModelCache.Recording.self, from: Data(#"{"changes":[]}"#.utf8))

    XCTAssertNil(recording.seconds)
  }

  func testCacheMissDoesNotCallTheModel() async throws {
    do {
      _ = try await responses(
        from: ReceiptModelCache.model(
          wrapping: unreachable, in: makeCacheDirectory(), cachedOnly: true),
        pages: [makePage(gray: 255)])
      XCTFail("Expected a cache miss")
    } catch let error as ReceiptModelCache.CacheError {
      guard case .cacheMiss = error else { return XCTFail("Unexpected error: \(error)") }
    }
  }

  func testLiveRunPassesResponsesThrough() async throws {
    let streamed = try await responses(
      from: ReceiptModelCache.model(
        wrapping: recorded, in: makeCacheDirectory(), cachedOnly: false),
      pages: [makePage(gray: 255)])

    let expected = try await responses(from: recorded, pages: [])
    XCTAssertEqual(streamed, expected)
  }

  func testFailedLiveRunIsNotCached() async throws {
    let directory = makeCacheDirectory()
    let page = try makePage(gray: 255)
    let failing = ReceiptModel { _, _ in
      AsyncThrowingStream { $0.finish(throwing: ReceiptParserError.serviceUnavailable) }
    }

    _ = try? await responses(
      from: ReceiptModelCache.model(wrapping: failing, in: directory, cachedOnly: false),
      pages: [page])

    XCTAssertFalse(
      FileManager.default.fileExists(
        atPath: try ReceiptModelCache.cacheURL(for: [page], in: directory).path))
  }

  func testStoppedLiveRunIsNotCached() async throws {
    let directory = makeCacheDirectory()
    let page = try makePage(gray: 255)
    let endless = ReceiptModel { _, _ in
      AsyncThrowingStream { continuation in
        continuation.yield(try! GeneratedContent(json: #"{"merchantName": "Ca"}"#))
      }
    }
    let model = ReceiptModelCache.model(wrapping: endless, in: directory, cachedOnly: false)

    let read = Task {
      for try await _ in model.respond([page], .standard) {}
    }
    try await Task.sleep(for: .milliseconds(50))
    read.cancel()
    _ = await read.result
    try await Task.sleep(for: .milliseconds(50))

    XCTAssertFalse(
      FileManager.default.fileExists(
        atPath: try ReceiptModelCache.cacheURL(for: [page], in: directory).path))
  }

  func testModelReceivesPagesInGivenOrder() async throws {
    let pages = [
      makePage(image: try makeImage(gray: 255)), makePage(image: try makeImage(gray: 0)),
    ]
    let model = ReceiptModel { received, _ in
      XCTAssertTrue(zip(received, pages).allSatisfy { $0.image === $1.image })
      XCTAssertEqual(received.count, pages.count)
      return AsyncThrowingStream { $0.finish() }
    }

    _ = try await responses(
      from: ReceiptModelCache.model(wrapping: model, in: makeCacheDirectory(), cachedOnly: false),
      pages: pages)
  }

  func testRecordingRestoresResponsesThatShrink() {
    var recording = ReceiptModelCache.Recording()
    for response in ["{\"a\": \"é\"}", "{\"a\": \"éx\"}", "{}", "{\"b\": 1}"] {
      recording.append(response)
    }

    XCTAssertEqual(recording.responses, ["{\"a\": \"é\"}", "{\"a\": \"éx\"}", "{}", "{\"b\": 1}"])
  }

  func testRecordingStoresOnlyWhatEachResponseAdds() {
    var recording = ReceiptModelCache.Recording()
    recording.append("{\"items\": [1]}")
    recording.append("{\"items\": [1, 2]}")

    XCTAssertEqual(recording.changes.last?.keep, 12)
    XCTAssertEqual(recording.changes.last?.append, ", 2]}")
  }

  private static let responses = [
    #"{"merchantName": "Ca"}"#,
    #"{"merchantName": "Cafe", "items": [{"description": "Tea"}]}"#,
  ]

  private var recorded: ReceiptModel {
    ReceiptModel.replaying(Self.responses.map { try! GeneratedContent(json: $0) })
  }

  private var unreachable: ReceiptModel {
    ReceiptModel { _, _ in
      XCTFail("Model should not be called")
      return AsyncThrowingStream { $0.finish() }
    }
  }

  /// The JSON of every response `model` streams for `pages`.
  private func responses(from model: ReceiptModel, pages: [ReceiptPage]) async throws -> [String] {
    var responses: [String] = []
    for try await content in model.respond(pages, .standard) {
      responses.append(try ReceiptModelCache.canonicalJSON(content))
    }
    return responses
  }

  /// A cache directory only this test uses, removed when the test ends.
  private func makeCacheDirectory() -> URL {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
    return directory
  }

  private func makePage(gray: UInt8) throws -> ReceiptPage {
    makePage(image: try makeImage(gray: gray))
  }

  private func makeImage(gray: UInt8) throws -> CGImage {
    let data = Data([gray, gray, gray, 255, gray, gray, gray, 255])
    let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
    return try XCTUnwrap(
      CGImage(
        width: 2,
        height: 1,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: 8,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent))
  }

  private func makePage(
    image: CGImage,
    orientation: CGImagePropertyOrientation = .up
  ) -> ReceiptPage {
    ReceiptPage(image: image, orientation: orientation)
  }
}
