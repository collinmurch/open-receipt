import ReceiptKit
import Testing

@testable import open_receipt

struct ReceiptParsingClientTests {
  @Test func sampleClientIsMarkedAsSampleData() {
    #expect(ReceiptParsingClient.sample.usesSampleData)
  }

  @Test func sampleClientParsesWithoutReceiptPages() async throws {
    let receipt = try await ReceiptParsingClient.sample(pacing: .zero).stream([]) { _ in }

    #expect(receipt.merchantName == "Juniper Market")
    #expect(receipt.items.count == 3)
    #expect(receipt.total == 29.50)
  }

  @Test func sampleClientStreamsItemsOneAtATime() async throws {
    let previews = Recorder<ReceiptParsePreview>()

    _ = try await ReceiptParsingClient.sample(pacing: .zero).stream([]) { preview in
      await previews.append(preview)
    }

    let itemCounts = await previews.values.map(\.items.count)
    #expect(itemCounts.first == 0)
    #expect(itemCounts.contains(1))
    #expect(itemCounts.last == 3)
  }

  @Test func sampleClientStreamsItemNamesBeforeTotals() async throws {
    let previews = Recorder<ReceiptParsePreview>()

    _ = try await ReceiptParsingClient.sample(pacing: .zero).stream([]) { preview in
      await previews.append(preview)
    }

    let values = await previews.values
    #expect(
      values.contains { preview in
        preview.items.first?.description == "Breakfast"
          && preview.items.first?.lineTotal == nil
      })
  }

  @Test func clientWithoutProgressIgnoresPreviews() async throws {
    let client = ReceiptParsingClient { _ in
      ParsedReceipt(merchantName: "Cafe")
    }

    let receipt = try await client.stream([]) { _ in }

    #expect(receipt.merchantName == "Cafe")
  }
}
