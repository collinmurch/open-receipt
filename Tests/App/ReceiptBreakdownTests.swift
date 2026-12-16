import ReceiptKit
import SwiftUI
import Testing

@testable import SplitKit
@testable import open_receipt

@MainActor
struct ReceiptBreakdownTests {
  @Test func personTitleNamesMerchantAndPerson() throws {
    let draft = makeSplitDraft()
    let share = draft.splitCalculation.participantShares[1]

    let breakdown = try #require(draft.breakdown(for: share, accentScheme: .light))

    #expect(breakdown.title == "Cafe – Sam")
  }

  @Test func groupTitleIsMerchant() throws {
    let breakdown = try #require(makeSplitDraft().allBreakdowns(accentScheme: .light)?.first)

    #expect(breakdown.title == "Cafe")
  }

  @Test func titleFallsBackWithoutMerchant() throws {
    var draft = makeSplitDraft()
    draft.merchantName = "  "

    let breakdown = try #require(draft.allBreakdowns(accentScheme: .light)?.first)

    #expect(breakdown.title == "Receipt")
  }

  @Test func fileNameReplacesPathSeparators() throws {
    var draft = makeSplitDraft()
    draft.merchantName = "Bar/Grill: Downtown"

    let breakdown = try #require(draft.allBreakdowns(accentScheme: .light)?.first)

    #expect(breakdown.fileName == "Bar-Grill- Downtown")
  }

  @Test func groupIncludesEveryone() throws {
    let breakdown = try #require(makeSplitDraft().allBreakdowns(accentScheme: .light)?.first)

    guard case .group(let shares) = breakdown.content else {
      Issue.record("Expected a group")
      return
    }
    #expect(shares.count == 2)
  }

  @Test func groupTotalSumsShares() throws {
    let breakdown = try #require(makeSplitDraft().allBreakdowns(accentScheme: .light)?.first)

    #expect(breakdown.total == 40)
  }

  @Test func personMessageNamesMerchantAndShare() throws {
    let draft = makeSplitDraft()
    let share = draft.splitCalculation.participantShares[1]

    let breakdown = try #require(draft.breakdown(for: share, accentScheme: .light))

    #expect(breakdown.messageBody == "Here’s your share of Cafe: $30.00.")
  }

  @Test func groupMessageNamesMerchantAndTotal() throws {
    let breakdown = try #require(makeSplitDraft().allBreakdowns(accentScheme: .light)?.first)

    #expect(breakdown.messageBody == "Here’s how we split Cafe: $40.00 total.")
  }

  @Test func allBreakdownsLeadWithOverview() throws {
    let breakdowns = try #require(makeSplitDraft().allBreakdowns(accentScheme: .light))

    guard case .group = breakdowns.first?.content else {
      Issue.record("Expected the overview")
      return
    }
  }

  @Test func allBreakdownsIncludeEachPerson() throws {
    let breakdowns = try #require(makeSplitDraft().allBreakdowns(accentScheme: .light))

    #expect(breakdowns.count == 3)
    #expect(breakdowns.last?.title == "Cafe – Sam")
  }

  @Test func unassignedItemsWithholdAllBreakdowns() {
    var draft = makeSplitDraft()
    draft.items[0].participantIDs = []

    #expect(draft.allBreakdowns(accentScheme: .light) == nil)
  }

  @Test func unassignedItemsWithholdBreakdown() {
    var draft = makeSplitDraft()
    draft.items[0].participantIDs = []

    #expect(draft.allBreakdowns(accentScheme: .light)?.first == nil)
  }

  @Test func rendersPNGAtCardWidth() async throws {
    let breakdown = try #require(makeSplitDraft().allBreakdowns(accentScheme: .light)?.first)

    let png = await ReceiptBreakdownRenderer.pngData(for: breakdown)
    let data = try #require(png)
    let image = try #require(UIImage(data: data)?.cgImage)

    #expect(CGFloat(image.width) == ReceiptBreakdownRenderer.width * ReceiptBreakdownRenderer.scale)
  }

  @Test func rendersSinglePagePDF() throws {
    let breakdown = try #require(makeSplitDraft().allBreakdowns(accentScheme: .light)?.first)

    let data = try #require(ReceiptBreakdownRenderer.pdfData(for: breakdown))
    let document = try #require(CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init))

    #expect(document.numberOfPages == 1)
  }

  private func makeSplitDraft() -> ReceiptDraft {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 10, "Breakfast": 30])
    let secondPerson = draft.addManualParticipant(named: "Sam")
    draft.items[0].participantIDs = [draft.ownerID]
    draft.items[1].participantIDs = [secondPerson.id]
    return draft
  }
}
