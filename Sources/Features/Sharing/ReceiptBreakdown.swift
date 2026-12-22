import CoreTransferable
import ReceiptKit
import SplitKit
import SwiftUI
import UniformTypeIdentifiers

/// A finished split as it is shared: one person's share, or everyone's. It copies what it shows
/// out of the receipt, so it renders the same however the receipt changes afterward.
nonisolated struct ReceiptBreakdown: Equatable, Sendable {
  enum Content: Equatable, Sendable {
    case person(ReceiptParticipantShare)
    case group([ReceiptParticipantShare])
  }

  let merchantName: String
  let purchaseDate: Date
  let currency: String
  let adjustmentMethod: ReceiptAdjustmentSplitMethod
  let style: ReceiptBackgroundStyle
  /// The appearance the sender sees the receipt in, so the card's accent matches their tint.
  let accentScheme: ColorScheme
  let content: Content
  let payer: ReceiptParticipant?
  /// The contact photos of the people it shows, captured because the card is drawn at once.
  var photos: [ReceiptParticipant.ID: Data] = [:]

  var merchantTitle: String {
    merchantName.merchantTitle
  }

  var title: String {
    switch content {
    case .person(let share):
      "\(merchantTitle) – \(share.participant.displayName)"
    case .group:
      merchantTitle
    }
  }

  /// `title` without characters a file name can't hold.
  var fileName: String {
    title.replacing(/[\/:\\]/, with: "-")
  }

  /// The text sent with the breakdown when it is messaged.
  var messageBody: String {
    let amount = total.formatted(.currency(code: currency))
    let split =
      switch content {
      case .person: "Here’s your share of \(merchantTitle): \(amount)."
      case .group: "Here’s how we split \(merchantTitle): \(amount) total."
      }
    return otherPayerName.map { "\(split) \($0) paid." } ?? split
  }

  /// Who paid, when it wasn't the sender. A breakdown the sender paid for speaks for itself, and
  /// may only know them as "Me".
  var otherPayerName: String? {
    guard let payer, !payer.source.isCurrentUser else { return nil }
    return payer.displayName
  }

  var total: Money {
    ReceiptCurrency.amount(minorUnits: shares.reduce(0) { $0 + $1.units }, code: currency)
  }

  var shares: [ReceiptParticipantShare] {
    switch content {
    case .person(let share): [share]
    case .group(let shares): shares
    }
  }
}

extension ReceiptDraft {
  /// The breakdown of one person's share, once every item is assigned.
  func breakdown(
    for share: ReceiptParticipantShare,
    accentScheme: ColorScheme,
    photos: ContactPhotos? = nil
  ) -> ReceiptBreakdown? {
    guard splitCalculation.unassignedItemCount == 0 else { return nil }
    return breakdown(.person(share), accentScheme: accentScheme, photos: photos)
  }

  /// The overview followed by each person's breakdown, once every item is assigned.
  func allBreakdowns(
    accentScheme: ColorScheme,
    photos: ContactPhotos? = nil
  ) -> [ReceiptBreakdown]? {
    let split = splitCalculation
    guard split.unassignedItemCount == 0 else { return nil }
    let contents: [ReceiptBreakdown.Content] =
      [.group(split.participantShares)] + split.participantShares.map { .person($0) }
    return contents.map { breakdown($0, accentScheme: accentScheme, photos: photos) }
  }

  private func breakdown(
    _ content: ReceiptBreakdown.Content,
    accentScheme: ColorScheme,
    photos: ContactPhotos?
  ) -> ReceiptBreakdown {
    var breakdown = ReceiptBreakdown(
      merchantName: merchantName,
      purchaseDate: purchaseDate,
      currency: displayCurrency,
      adjustmentMethod: adjustmentSplitMethod,
      style: backgroundStyle,
      accentScheme: accentScheme,
      content: content,
      payer: payer)
    if let photos {
      for share in breakdown.shares {
        breakdown.photos[share.id] = photos[share.participant.source.contactIdentifier]
      }
    }
    return breakdown
  }
}

nonisolated extension ReceiptBreakdown: Transferable {
  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .png) { breakdown in
      try await ReceiptBreakdownRenderer.png(for: breakdown).value.orThrow()
    }
    .suggestedFileName { $0.fileName }
    DataRepresentation(exportedContentType: .pdf) { breakdown in
      try await ReceiptBreakdownRenderer.pdfData(for: breakdown).orThrow()
    }
    .suggestedFileName { $0.fileName }
  }
}

private nonisolated struct ReceiptBreakdownRenderingError: Error {}

nonisolated extension Data? {
  fileprivate func orThrow() throws -> Data {
    guard let self else { throw ReceiptBreakdownRenderingError() }
    return self
  }
}
