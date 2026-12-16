import CoreGraphics
import CryptoKit
import Foundation
import FoundationModels
import ImageIO
import ReceiptKit

/// Records each response the model streams and replays it, so a cached run reads the receipt
/// through the same parser path as a live one, previews and limits included.
enum ReceiptModelCache {
  /// A model that answers from `directory` when `cachedOnly`, and otherwise asks `live` and
  /// records what it streams. A replay passes `onReplay` how many seconds the live read took,
  /// or `nil` for a recording made before readings were timed.
  static func model(
    wrapping live: ReceiptModel,
    in directory: URL,
    cachedOnly: Bool,
    onReplay: @escaping @Sendable (Double?) -> Void = { _ in }
  ) -> ReceiptModel {
    ReceiptModel { pages, configuration in
      do {
        let url = try cacheURL(for: pages, configuration: configuration, in: directory)
        if cachedOnly {
          let saved = try recording(at: url)
          onReplay(saved.seconds)
          return try replay(saved)
        }
        return record(live.respond(pages, configuration), to: url)
      } catch {
        return AsyncThrowingStream { $0.finish(throwing: error) }
      }
    }
  }

  static func cacheURL(
    for pages: [ReceiptPage],
    configuration: ReceiptParserConfiguration = .standard,
    in directory: URL
  ) throws -> URL {
    let key = try cacheKey(for: pages, configuration: configuration)
    return directory.appending(path: "\(key).json")
  }

  /// Covers everything the model is sent. `pages` are the prepared pages, so a pixel limit is
  /// already in them.
  static func cacheKey(
    for pages: [ReceiptPage],
    configuration: ReceiptParserConfiguration = .standard
  ) throws -> String {
    var hasher = SHA256()
    hasher.update(data: Data("\(ReceiptModelContract.requestDescription)\n".utf8))
    if let variant = configuration.variantDescription {
      hasher.update(data: Data("\(variant)\n".utf8))
    }
    for (index, page) in pages.enumerated() {
      let image = page.image
      guard let pixels = image.dataProvider?.data as Data? else {
        throw CacheError.imageDataUnavailable
      }
      let header = [
        image.width, image.height, image.bitsPerPixel, image.bytesPerRow,
        Int(image.bitmapInfo.rawValue), Int(page.orientation.rawValue),
      ]
      hasher.update(data: Data("\(ReceiptModelContract.imageLabel(at: index)) \(header)\n".utf8))
      hasher.update(data: pixels)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  private static func recording(at url: URL) throws -> Recording {
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw CacheError.cacheMiss(url.deletingPathExtension().lastPathComponent)
    }
    return try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url))
  }

  private static func replay(_ recording: Recording) throws -> ReceiptModel.Responses {
    let content = try recording.responses.map(GeneratedContent.init(json:))
    return ReceiptModel.replaying(content).respond([], .standard)
  }

  private static func record(
    _ responses: ReceiptModel.Responses,
    to url: URL
  ) -> ReceiptModel.Responses {
    AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
      let task = Task {
        let clock = ContinuousClock()
        let started = clock.now
        var recording = Recording()
        do {
          for try await content in responses {
            recording.append(try canonicalJSON(content))
            continuation.yield(content)
          }
          // A stopped read ends the stream without an error, and must not be saved as finished.
          try Task.checkCancellation()
          recording.seconds = (clock.now - started) / .seconds(1)
          try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
          try JSONEncoder().encode(recording).write(to: url, options: .atomic)
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  /// `content` as JSON with sorted keys. Its own JSON orders keys differently from one response
  /// to the next, which would leave nothing for a recording's changes to keep.
  static func canonicalJSON(_ content: GeneratedContent) throws -> String {
    let object = try JSONSerialization.jsonObject(
      with: Data(content.jsonString.utf8), options: .fragmentsAllowed)
    let data = try JSONSerialization.data(
      withJSONObject: object, options: [.sortedKeys, .fragmentsAllowed])
    return String(decoding: data, as: UTF8.self)
  }

  /// The responses of one read, each stored as what it changes in the one before. A response
  /// repeats the one before it and adds a little, so storing each in full would grow with the
  /// square of its length.
  struct Recording: Codable {
    struct Change: Codable {
      /// How many of the previous response's Unicode scalars this one starts with.
      let keep: Int
      let append: String
    }

    private(set) var changes: [Change] = []
    /// How long the live read took.
    var seconds: Double?
    private var last: [Unicode.Scalar] = []

    private enum CodingKeys: String, CodingKey {
      case changes
      case seconds
    }

    mutating func append(_ response: String) {
      let scalars = Array(response.unicodeScalars)
      let keep = zip(last, scalars).prefix { $0 == $1 }.count
      var appended = String.UnicodeScalarView()
      appended.append(contentsOf: scalars[keep...])
      changes.append(Change(keep: keep, append: String(appended)))
      last = scalars
    }

    var responses: [String] {
      var previous = String.UnicodeScalarView()
      return changes.map { change in
        var response = String.UnicodeScalarView()
        response.append(contentsOf: previous.prefix(change.keep))
        response.append(contentsOf: change.append.unicodeScalars)
        previous = response
        return String(response)
      }
    }
  }

  enum CacheError: LocalizedError {
    case cacheMiss(String)
    case imageDataUnavailable

    var errorDescription: String? {
      switch self {
      case .cacheMiss(let key): "No cached response exists for request \(key)."
      case .imageDataUnavailable: "Could not read receipt page pixels."
      }
    }
  }
}
