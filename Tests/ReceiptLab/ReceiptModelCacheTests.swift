import CoreGraphics
import Foundation
import FoundationModels
import ImageIO
import ReceiptKit
import Synchronization
import Testing

@testable import ReceiptLab

final class ReceiptModelCacheTests {
  /// A cache directory only this test uses, removed when the test ends.
  private let cache = FileManager.default.temporaryDirectory
    .appending(path: UUID().uuidString, directoryHint: .isDirectory)

  deinit {
    try? FileManager.default.removeItem(at: cache)
  }

  @Test func identicalPagesHaveIdenticalCacheKeys() throws {
    let page = try makePage(gray: 255)

    #expect(try ReceiptModelCache.cacheKey(for: [page]) == ReceiptModelCache.cacheKey(for: [page]))
  }

  @Test func configurationVariantInvalidatesCacheKey() throws {
    let page = try makePage(gray: 255)

    #expect(
      try ReceiptModelCache.cacheKey(for: [page])
        != ReceiptModelCache.cacheKey(
          for: [page], configuration: .init(reasoningLevel: .light)))
  }

  @Test func pixelLimitsHaveDistinctCacheKeys() throws {
    let page = try makePage(gray: 255)

    #expect(
      try ReceiptModelCache.cacheKey(for: [page], configuration: .init(maxPixelDimension: 1024))
        != ReceiptModelCache.cacheKey(for: [page], configuration: .init(maxPixelDimension: 2048)))
  }

  @Test func imageChangeInvalidatesCacheKey() throws {
    #expect(
      try ReceiptModelCache.cacheKey(for: [makePage(gray: 255)])
        != ReceiptModelCache.cacheKey(for: [makePage(gray: 0)]))
  }

  @Test func orientationChangeInvalidatesCacheKey() throws {
    let image = try makeImage(gray: 255)

    #expect(
      try ReceiptModelCache.cacheKey(for: [makePage(image: image, orientation: .up)])
        != ReceiptModelCache.cacheKey(for: [makePage(image: image, orientation: .right)]))
  }

  @Test func pageOrderChangesCacheKey() throws {
    let white = try makePage(gray: 255)
    let black = try makePage(gray: 0)

    #expect(
      try ReceiptModelCache.cacheKey(for: [white, black])
        != ReceiptModelCache.cacheKey(for: [black, white]))
  }

  @Test func cachedRunReplaysWithoutCallingTheModel() async throws {
    let page = try makePage(gray: 255)
    _ = try await responses(
      from: ReceiptModelCache.model(wrapping: recorded(), in: cache, cachedOnly: false),
      pages: [page])

    let replayed = try await responses(
      from: ReceiptModelCache.model(wrapping: unreachable, in: cache, cachedOnly: true),
      pages: [page])

    let expected = try await responses(from: recorded(), pages: [page])
    #expect(replayed == expected)
  }

  @Test func replayReportsHowLongTheLiveReadTook() async throws {
    let page = try makePage(gray: 255)
    _ = try await responses(
      from: ReceiptModelCache.model(wrapping: recorded(), in: cache, cachedOnly: false),
      pages: [page])
    let reported = Mutex<Double?>(nil)

    _ = try await responses(
      from: ReceiptModelCache.model(
        wrapping: unreachable, in: cache, cachedOnly: true,
        onReplay: { seconds in reported.withLock { $0 = seconds } }),
      pages: [page])

    #expect(reported.withLock { $0 } != nil)
  }

  @Test func recordingMadeBeforeTimingHasNoDuration() throws {
    let recording = try JSONDecoder().decode(
      ReceiptModelCache.Recording.self, from: Data(#"{"changes":[]}"#.utf8))

    #expect(recording.seconds == nil)
  }

  @Test func cacheMissDoesNotCallTheModel() async throws {
    let error = await #expect(throws: ReceiptModelCache.CacheError.self) {
      try await responses(
        from: ReceiptModelCache.model(wrapping: unreachable, in: cache, cachedOnly: true),
        pages: [makePage(gray: 255)])
    }
    guard case .cacheMiss = error else {
      Issue.record("\(String(describing: error)) isn't a cache miss")
      return
    }
  }

  @Test func liveRunPassesResponsesThrough() async throws {
    let streamed = try await responses(
      from: ReceiptModelCache.model(
        wrapping: recorded(), in: cache, cachedOnly: false),
      pages: [makePage(gray: 255)])

    let expected = try await responses(from: recorded(), pages: [])
    #expect(streamed == expected)
  }

  @Test func failedLiveRunIsNotCached() async throws {
    let page = try makePage(gray: 255)
    let failing = ReceiptModel { _, _ in
      AsyncThrowingStream { $0.finish(throwing: ReceiptParserError.serviceUnavailable) }
    }

    _ = try? await responses(
      from: ReceiptModelCache.model(wrapping: failing, in: cache, cachedOnly: false),
      pages: [page])

    #expect(
      !FileManager.default.fileExists(
        atPath: try ReceiptModelCache.cacheURL(for: [page], in: cache).path))
  }

  @Test func stoppedLiveRunIsNotCached() async throws {
    let page = try makePage(gray: 255)
    let endless = ReceiptModel { _, _ in
      AsyncThrowingStream { continuation in
        continuation.yield(try! GeneratedContent(json: #"{"merchantName": "Ca"}"#))
      }
    }
    let model = ReceiptModelCache.model(wrapping: endless, in: cache, cachedOnly: false)

    let read = Task {
      for try await _ in model.respond([page], .standard) {}
    }
    try await Task.sleep(for: .milliseconds(50))
    read.cancel()
    _ = await read.result
    try await Task.sleep(for: .milliseconds(50))

    #expect(
      !FileManager.default.fileExists(
        atPath: try ReceiptModelCache.cacheURL(for: [page], in: cache).path))
  }

  @Test func modelReceivesPagesInGivenOrder() async throws {
    let pages = [
      makePage(image: try makeImage(gray: 255)), makePage(image: try makeImage(gray: 0)),
    ]
    let model = ReceiptModel { received, _ in
      #expect(zip(received, pages).allSatisfy { $0.image === $1.image })
      #expect(received.count == pages.count)
      return AsyncThrowingStream { $0.finish() }
    }

    _ = try await responses(
      from: ReceiptModelCache.model(wrapping: model, in: cache, cachedOnly: false),
      pages: pages)
  }

  @Test func recordingRestoresResponsesThatShrink() {
    var recording = ReceiptModelCache.Recording()
    for response in ["{\"a\": \"é\"}", "{\"a\": \"éx\"}", "{}", "{\"b\": 1}"] {
      recording.append(response)
    }

    #expect(recording.responses == ["{\"a\": \"é\"}", "{\"a\": \"éx\"}", "{}", "{\"b\": 1}"])
  }

  @Test func recordingStoresOnlyWhatEachResponseAdds() {
    var recording = ReceiptModelCache.Recording()
    recording.append("{\"items\": [1]}")
    recording.append("{\"items\": [1, 2]}")

    #expect(recording.changes.last?.keep == 12)
    #expect(recording.changes.last?.append == ", 2]}")
  }

  private static let responses = [
    #"{"merchantName": "Ca"}"#,
    #"{"merchantName": "Cafe", "items": [{"description": "Tea"}]}"#,
  ]

  private func recorded() throws -> ReceiptModel {
    ReceiptModel.replaying(try Self.responses.map { try GeneratedContent(json: $0) })
  }

  private var unreachable: ReceiptModel {
    ReceiptModel { _, _ in
      Issue.record("Model should not be called")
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

  private func makePage(gray: UInt8) throws -> ReceiptPage {
    makePage(image: try makeImage(gray: gray))
  }

  private func makeImage(gray: UInt8) throws -> CGImage {
    let data = Data([gray, gray, gray, 255, gray, gray, gray, 255])
    let provider = try #require(CGDataProvider(data: data as CFData))
    return try #require(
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
