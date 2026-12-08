// The simulator runtime lacks the parser's FoundationModels symbols, so it reads sample receipts.
#if os(macOS) || !targetEnvironment(simulator)
  import Foundation
  import FoundationModels
  import Synchronization

  /// The model that reads receipts. `ReceiptParser.read` turns its responses into a receipt, so a
  /// recorded or scripted model is read exactly the way the live one is.
  public nonisolated struct ReceiptModel: Sendable {
    /// The response so far, each time it grows. `ReceiptParser.read` passes the model's errors on
    /// unchanged, so the live model throws `ReceiptParserError`s, or `CancellationError` once the
    /// read is cancelled.
    public typealias Responses = AsyncThrowingStream<GeneratedContent, any Error>

    /// Starts reading `pages`, which `ReceiptParser.read` has already prepared to send.
    public let respond: @Sendable ([ReceiptPage], ReceiptParserConfiguration) -> Responses
    /// Prepares the model ahead of a likely read, such as when the scanner opens.
    public let prewarm: @Sendable () -> Void
    /// The model's availability and quota. Reading it inside a SwiftUI view body tracks changes.
    public let status: @Sendable () -> ReceiptModelStatus
    /// Shows the system offer to raise the reading limit, when one exists.
    public let showLimitIncrease: @Sendable () -> Void

    public init(
      respond: @escaping @Sendable ([ReceiptPage], ReceiptParserConfiguration) -> Responses,
      prewarm: @escaping @Sendable () -> Void = {},
      status: @escaping @Sendable () -> ReceiptModelStatus = { .available },
      showLimitIncrease: @escaping @Sendable () -> Void = {}
    ) {
      self.respond = respond
      self.prewarm = prewarm
      self.status = status
      self.showLimitIncrease = showLimitIncrease
    }

    /// Streams `content` in order, as a model that wrote them would: each is handed over only when
    /// the reader asks for the next.
    public static func replaying(_ content: [GeneratedContent]) -> ReceiptModel {
      ReceiptModel { _, _ in
        let remaining = Remaining(content)
        return AsyncThrowingStream { remaining.next() }
      }
    }

    private final class Remaining: Sendable {
      private let content: Mutex<ArraySlice<GeneratedContent>>

      init(_ content: [GeneratedContent]) {
        self.content = Mutex(content[...])
      }

      func next() -> GeneratedContent? {
        content.withLock { $0.popFirst() }
      }
    }
  }

  extension ReceiptModel {
    /// The live model on Private Cloud Compute.
    public static let privateCloudCompute = ReceiptModel(
      respond: { pages, configuration in
        PrivateCloudCompute.respond(to: pages, configuration: configuration)
      },
      prewarm: { PrivateCloudCompute.prewarm() },
      status: { PrivateCloudCompute.status() },
      showLimitIncrease: { PrivateCloudCompute.model.quotaUsage.limitIncreaseSuggestion?.show() })
  }

  nonisolated enum PrivateCloudCompute {
    static let model = PrivateCloudComputeLanguageModel()
    private static let prewarmedSession = Mutex<LanguageModelSession?>(nil)

    private static func makeSession() -> LanguageModelSession {
      LanguageModelSession(model: model, instructions: ReceiptModelContract.instructions)
    }

    /// A session is warmed only when none is waiting, and the next read takes it.
    static func prewarm() {
      guard model.isAvailable, prewarmedSession.withLock({ $0 == nil }) else { return }
      let session = makeSession()
      session.prewarm(promptPrefix: Prompt { ReceiptModelContract.prompt })
      prewarmedSession.withLock { $0 = session }
    }

    static func status() -> ReceiptModelStatus {
      if case .unavailable(let reason) = model.availability {
        return .unavailable(description(of: reason))
      }
      let quota = model.quotaUsage
      let canIncreaseLimit = quota.limitIncreaseSuggestion != nil
      switch quota.status {
      case .limitReached:
        return .limitReached(resetDate: quota.resetDate, canIncreaseLimit: canIncreaseLimit)
      case .belowLimit(let usage):
        return usage.isApproachingLimit
          ? .approachingLimit(canIncreaseLimit: canIncreaseLimit) : .available
      @unknown default:
        return .available
      }
    }

    // Each element is the whole response so far, so only the newest needs keeping.
    static func respond(
      to pages: [ReceiptPage],
      configuration: ReceiptParserConfiguration
    ) -> ReceiptModel.Responses {
      AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
        let task = Task {
          do {
            for try await snapshot in try stream(pages: pages, configuration: configuration) {
              continuation.yield(snapshot.rawContent)
            }
            continuation.finish()
          } catch is CancellationError {
            continuation.finish(throwing: CancellationError())
          } catch {
            continuation.finish(throwing: parserError(for: error))
          }
        }
        continuation.onTermination = { _ in task.cancel() }
      }
    }

    private static func stream(
      pages: [ReceiptPage],
      configuration: ReceiptParserConfiguration
    ) throws -> LanguageModelSession.ResponseStream<ReceiptModelContract.Response> {
      if case .unavailable(let reason) = model.availability {
        throw ReceiptParserError.modelUnavailable(description(of: reason))
      }
      guard model.capabilities.contains(.guidedGeneration), model.capabilities.contains(.vision)
      else {
        throw ReceiptParserError.unsupportedModel
      }
      let attachments = pages.enumerated().map { index, page in
        Attachment(page.image, orientation: page.orientation)
          .label(ReceiptModelContract.imageLabel(at: index))
      }
      let prompt = Prompt {
        ReceiptModelContract.prompt
        attachments
      }
      let session = prewarmedSession.withLock { $0.take() } ?? makeSession()
      return session.streamResponse(
        to: prompt,
        generating: ReceiptModelContract.Response.self,
        options: GenerationOptions(samplingMode: .greedy),
        contextOptions: ContextOptions(reasoningLevel: configuration.reasoningLevel.modelValue))
    }

    static func parserError(for error: any Error) -> ReceiptParserError {
      switch error {
      case let error as ReceiptParserError:
        return error
      case let error as PrivateCloudComputeLanguageModel.Error:
        switch error {
        case .quotaLimitReached(let details):
          return .quotaLimitReached(resetDate: details.resetDate)
        case .networkFailure:
          return .connectionUnavailable
        case .serviceUnavailable:
          return .serviceUnavailable
        @unknown default:
          return .invalidResponse(error.localizedDescription)
        }
      case let error as LanguageModelError:
        switch error {
        case .rateLimited(let details):
          return .rateLimited(resetDate: details.resetDate)
        case .timeout:
          return .timedOut
        case .guardrailViolation, .refusal:
          return .refused
        case .contextSizeExceeded:
          return .tooManyPages
        default:
          return .invalidResponse(error.localizedDescription)
        }
      case is URLError:
        return .connectionUnavailable
      default:
        return .invalidResponse(error.localizedDescription)
      }
    }

    private static func description(
      of reason: PrivateCloudComputeLanguageModel.Availability.UnavailableReason
    ) -> String {
      switch reason {
      case .deviceNotEligible:
        "Reading receipts needs a device that supports Apple Intelligence."
      case .systemNotReady:
        "Receipt reading isn’t ready yet. Make sure Apple Intelligence is turned on."
      @unknown default:
        "Receipt reading is unavailable on this device."
      }
    }
  }

  nonisolated extension ReceiptParserConfiguration.ReasoningLevel {
    fileprivate var modelValue: ContextOptions.ReasoningLevel {
      switch self {
      case .light: .light
      case .moderate: .moderate
      case .deep: .deep
      }
    }
  }
#endif
