import Foundation
import Testing

@testable import ReceiptKit

#if os(macOS)
  import FoundationModels
#endif

struct ReceiptParserSupportTests {
  @Test func previewItemTotalSumsKnownLineTotals() {
    let preview = ReceiptParsePreview(items: [
      .init(description: "Coffee", lineTotal: 4.5),
      .init(description: "Muffin"),
      .init(description: "Tea", lineTotal: 3),
    ])

    #expect(preview.itemTotal == 7.5)
  }

  @Test func connectionFailureIsRetryable() {
    #expect(ReceiptParserError.connectionUnavailable.isRetryable)
  }

  @Test func refusalIsNotRetryable() {
    #expect(!ReceiptParserError.refused.isRetryable)
  }

  #if os(macOS)
    @Test func previewReadsPartialResponse() throws {
      let partial = try ReceiptModelContract.Response.PartiallyGenerated(
        GeneratedContent(
          json: """
            {"merchantName": " Juniper Market ", "total": 36.94, "currency": "usd",
             "items": [{"description": "Cold Brew", "quantity": 1, "lineTotal": 6.5},
                       {"description": "Muf"}]}
            """))

      let preview = ReceiptModelContract.preview(from: partial)

      #expect(preview.merchantName == "Juniper Market")
      #expect(preview.total == 36.94)
      #expect(preview.currency == "USD")
      #expect(preview.items.map(\.description) == ["Cold Brew", "Muf"])
      #expect(preview.items.last?.lineTotal == nil)
    }

    @Test func previewHidesIncompleteCurrency() throws {
      let partial = try ReceiptModelContract.Response.PartiallyGenerated(
        GeneratedContent(json: #"{"currency": "US"}"#))

      #expect(ReceiptModelContract.preview(from: partial).currency == nil)
    }

    @Test func previewSkipsItemsWithoutDescription() throws {
      let partial = try ReceiptModelContract.Response.PartiallyGenerated(
        GeneratedContent(json: #"{"items": [{"lineTotal": 2}]}"#))

      #expect(ReceiptModelContract.preview(from: partial).items.isEmpty)
    }

    @Test func networkFailureMapsToConnectionFailure() {
      let error = PrivateCloudComputeLanguageModel.Error.networkFailure(
        .init(debugDescription: "offline"))

      #expect(PrivateCloudCompute.parserError(for: error) == .connectionUnavailable)
    }

    @Test func quotaFailureKeepsResetDate() {
      let resetDate = Date(timeIntervalSince1970: 2_000_000_000)
      let error = PrivateCloudComputeLanguageModel.Error.quotaLimitReached(
        .init(resetDate: resetDate, debugDescription: "limit"))

      #expect(
        PrivateCloudCompute.parserError(for: error) == .quotaLimitReached(resetDate: resetDate))
    }

    @Test func rateLimitMapsToRateLimited() {
      let error = LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "slow"))

      #expect(PrivateCloudCompute.parserError(for: error) == .rateLimited(resetDate: nil))
    }

    @Test func contextOverflowMapsToTooManyPages() {
      let error = LanguageModelError.contextSizeExceeded(
        .init(contextSize: 10, tokenCount: 20, debugDescription: "large"))

      #expect(PrivateCloudCompute.parserError(for: error) == .tooManyPages)
    }

    @Test func urlErrorMapsToConnectionFailure() {
      #expect(
        PrivateCloudCompute.parserError(for: URLError(.notConnectedToInternet))
          == .connectionUnavailable)
    }
  #endif
}
