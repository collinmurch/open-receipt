import Foundation

#if os(macOS) || !targetEnvironment(simulator)
  import FoundationModels
  import Synchronization
#endif

public nonisolated enum ReceiptParserError: Error, LocalizedError, Equatable {
  case emptyInput
  case modelUnavailable(String)
  case unsupportedModel
  case quotaLimitReached(resetDate: Date?)
  case rateLimited(resetDate: Date?)
  case connectionUnavailable
  case serviceUnavailable
  case timedOut
  case refused
  case tooManyPages
  case invalidResponse(String)

  public var errorDescription: String? {
    switch self {
    case .emptyInput:
      "No receipt images were supplied."
    case .modelUnavailable(let message):
      message
    case .unsupportedModel:
      "The available model does not support image-guided generation."
    case .quotaLimitReached(let resetDate):
      "You’ve reached today’s limit for reading receipts. \(Self.retryHint(after: resetDate))"
    case .rateLimited(let resetDate):
      "Too many receipts were read in a short time. \(Self.retryHint(after: resetDate))"
    case .connectionUnavailable:
      "Open Receipt couldn’t reach Private Cloud Compute. Check your connection and try again."
    case .serviceUnavailable:
      "Receipt reading is temporarily unavailable. Try again later."
    case .timedOut:
      "Reading the receipt took too long. Try again."
    case .refused:
      "These photos couldn’t be read as a receipt. Try reading the receipt again."
    case .tooManyPages:
      "These photos are too large to read together. Remove a photo and try again."
    case .invalidResponse(let message):
      "The receipt response was invalid: \(message)"
    }
  }

  /// Whether the same request can succeed when it is tried again later.
  public var isRetryable: Bool {
    switch self {
    case .emptyInput, .unsupportedModel, .refused, .tooManyPages: false
    default: true
    }
  }

  private static func retryHint(after resetDate: Date?) -> String {
    guard let resetDate, resetDate > .now else { return "Try again later." }
    let calendar = Calendar.current
    let time = resetDate.formatted(date: .omitted, time: .shortened)
    return calendar.isDateInToday(resetDate)
      ? "Try again after \(time)."
      : "Try again \(resetDate.formatted(.relative(presentation: .named)))."
  }
}

/// Whether receipt reading can run right now, for showing persistent status before a read.
public nonisolated enum ReceiptModelStatus: Sendable, Equatable {
  case available
  case approachingLimit(canIncreaseLimit: Bool)
  case limitReached(resetDate: Date?, canIncreaseLimit: Bool)
  case unavailable(String)
}

#if os(macOS) || !targetEnvironment(simulator)
  public nonisolated enum ReceiptParser {
    /// How long a read may run before it fails as `ReceiptParserError.timedOut`.
    public struct Limits: Sendable {
      /// Until the model writes anything, which includes sending the pages and reasoning.
      public var firstResponse: Duration
      /// Between two growths of the response once it has started.
      public var stall: Duration
      /// For the whole read. This also stops a model that keeps writing and never finishes.
      public var total: Duration

      public init(firstResponse: Duration, stall: Duration, total: Duration) {
        self.firstResponse = firstResponse
        self.stall = stall
        self.total = total
      }

      public static let standard = Limits(
        firstResponse: .seconds(120), stall: .seconds(45), total: .seconds(300))
    }

    /// Reads `pages` with `model`, reporting the receipt to `onPreview` as it is written.
    @concurrent public static func read(
      _ pages: [ReceiptPage],
      model: ReceiptModel = .privateCloudCompute,
      configuration: ReceiptParserConfiguration = .standard,
      limits: Limits = .standard,
      onPreview: @escaping @Sendable (ReceiptParsePreview) async -> Void = { _ in }
    ) async throws -> ParsedReceipt {
      guard !pages.isEmpty else { throw ReceiptParserError.emptyInput }
      let prepared = pages.map { $0.prepared(maxPixelDimension: configuration.maxPixelDimension) }
      let responses = model.respond(prepared, configuration)
      let content = try await withLimits(limits) { progress in
        try await finalContent(of: responses, progress: progress, onPreview: onPreview)
      }
      do {
        return ReceiptModelContract.receipt(from: try ReceiptModelContract.Response(content))
      } catch {
        throw ReceiptParserError.invalidResponse(error.localizedDescription)
      }
    }

    private static let previewInterval = Duration.milliseconds(60)

    private final class Progress: Sendable {
      private let lastResponse = Mutex<ContinuousClock.Instant?>(nil)

      var last: ContinuousClock.Instant? { lastResponse.withLock { $0 } }

      func record() {
        lastResponse.withLock { $0 = .now }
      }
    }

    /// Runs `body` against a watchdog that throws once a limit passes, which cancels `body`.
    private static func withLimits(
      _ limits: Limits,
      body: @escaping @Sendable (Progress) async throws -> GeneratedContent
    ) async throws -> GeneratedContent {
      let progress = Progress()
      let started = ContinuousClock.now
      return try await withThrowingTaskGroup(of: GeneratedContent?.self) { group in
        group.addTask { try await body(progress) }
        group.addTask {
          while true {
            let last = progress.last
            let idleDeadline = last.map { $0 + limits.stall } ?? started + limits.firstResponse
            let deadline = min(idleDeadline, started + limits.total)
            let now = ContinuousClock.now
            if now >= deadline { throw ReceiptParserError.timedOut }
            // Responses only move the deadline later, except the first, whose stall deadline
            // can come before the deadline for a first response.
            let wake = last == nil ? min(deadline, now + limits.stall) : deadline
            try await Task.sleep(until: wake, clock: .continuous)
          }
        }
        defer { group.cancelAll() }
        guard case let content?? = try await group.next() else { throw CancellationError() }
        return content
      }
    }

    private static func finalContent(
      of responses: ReceiptModel.Responses,
      progress: Progress,
      onPreview: @Sendable (ReceiptParsePreview) async -> Void
    ) async throws -> GeneratedContent {
      var latest: GeneratedContent?
      var reported = ReceiptParsePreview()
      var reportedAt = ContinuousClock.now
      func preview(of content: GeneratedContent) -> ReceiptParsePreview? {
        (try? ReceiptModelContract.Response.PartiallyGenerated(content))
          .map(ReceiptModelContract.preview(from:))
      }
      for try await content in responses {
        progress.record()
        latest = content
        guard let preview = preview(of: content) else { continue }
        let isNewRow = preview.items.count != reported.items.count
        guard preview != reported, isNewRow || reportedAt.duration(to: .now) >= previewInterval
        else { continue }
        reported = preview
        reportedAt = .now
        await onPreview(preview)
      }
      try Task.checkCancellation()
      guard let latest else {
        throw ReceiptParserError.invalidResponse("The model returned no content.")
      }
      // A response that came too soon after the last preview is reported once the read ends, so
      // the last preview is the whole receipt.
      if let preview = preview(of: latest), preview != reported {
        await onPreview(preview)
      }
      return latest
    }
  }
#endif
