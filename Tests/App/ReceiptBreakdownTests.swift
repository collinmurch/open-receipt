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

  @Test func messagesNameSomeoneElseWhoPaid() throws {
    var draft = makeSplitDraft()
    draft.setPayer(draft.participants[1].id)

    let breakdowns = try #require(draft.allBreakdowns(accentScheme: .light))

    #expect(breakdowns[0].messageBody == "Here’s how we split Cafe: $40.00 total. Sam paid.")
    #expect(breakdowns[1].messageBody == "Here’s your share of Cafe: $10.00. Sam paid.")
  }

  @Test func breakdownsDifferByWhoPaid() throws {
    var draft = makeSplitDraft()
    let paidByOwner = try #require(draft.allBreakdowns(accentScheme: .light))
    draft.setPayer(draft.participants[1].id)

    // Cards are cached by breakdown, so an equal one would keep showing the old payer.
    #expect(try #require(draft.allBreakdowns(accentScheme: .light)) != paidByOwner)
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

    let png = await ReceiptBreakdownRenderer.png(for: breakdown).value
    let data = try #require(png)
    let image = try #require(UIImage(data: data)?.cgImage)

    #expect(CGFloat(image.width) == ReceiptBreakdownRenderer.width * ReceiptBreakdownRenderer.scale)
  }

  /// Cards of different heights, since a height that rounds down could squeeze their smaller lines
  /// and leave the image's edges black. Only shared items have such a line.
  @Test(arguments: 0...4, 0...4)
  func cardCoversTheWholeImage(sharedItems: Int, ownItems: Int) throws {
    guard sharedItems + ownItems > 0 else { return }
    var draft = ReceiptDraft.fixture(
      items: [
        "Coffee": 10, "Breakfast": 30, "Juice": 5, "Toast": 6, "Eggs": 9, "Fruit": 8, "Tea": 4,
        "Bacon": 7,
      ], tax: 3, tip: 7, savings: 2)
    let sam = draft.addManualParticipant(named: "Sam")
    draft.items = draft.items.prefix(sharedItems + ownItems).enumerated().map { index, item in
      var item = item
      item.participantIDs = index < sharedItems ? [draft.ownerID, sam.id] : [sam.id]
      return item
    }

    for payer in [draft.ownerID, sam.id] {
      draft.setPayer(payer)
      for breakdown in try #require(draft.allBreakdowns(accentScheme: .light)) {
        let image = try #require(ReceiptBreakdownRenderer.image(for: breakdown)?.cgImage)
        let rows = try blackEdgeRows(of: image)
        #expect(rows == [0, 0], "\(breakdown.title) has black edges.")
      }
    }
  }

  @Test func rendersSinglePagePDF() throws {
    let breakdown = try #require(makeSplitDraft().allBreakdowns(accentScheme: .light)?.first)

    let data = try #require(ReceiptBreakdownRenderer.pdfData(for: breakdown))
    let document = try #require(CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init))

    #expect(document.numberOfPages == 1)
  }

  /// How many rows at the top and bottom of `image` are black down its middle, where nothing was
  /// drawn, since a card's own colors are all light there.
  private func blackEdgeRows(of image: CGImage) throws -> [Int] {
    var pixels = [UInt8](repeating: 0, count: image.height)
    let context = try #require(
      CGContext(
        data: &pixels, width: 1, height: image.height, bitsPerComponent: 8, bytesPerRow: 1,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    context.draw(
      image, in: CGRect(x: -image.width / 2, y: 0, width: image.width, height: image.height))
    context.flush()
    // Partly covered rows are darker than the card without being black.
    func isDark(_ pixel: UInt8) -> Bool { pixel < 150 }
    return [pixels.prefix(while: isDark).count, pixels.reversed().prefix(while: isDark).count]
  }

  private func makeSplitDraft() -> ReceiptDraft {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 10, "Breakfast": 30])
    let secondPerson = draft.addManualParticipant(named: "Sam")
    draft.items[0].participantIDs = [draft.ownerID]
    draft.items[1].participantIDs = [secondPerson.id]
    return draft
  }
}
