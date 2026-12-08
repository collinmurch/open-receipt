import Foundation
import ReceiptKit

nonisolated struct ReceiptSummary: Codable, Identifiable, Equatable, Sendable {
  let id: UUID
  let updatedAt: Date
  let capturedAt: Date
  let backgroundStyle: ReceiptBackgroundStyle
  let recognitionStatus: ReceiptDocument.Recognition.Status
  let merchantName: String?
  let localDate: String?
  let total: Money?
  let currency: String?
  let isUnavailable: Bool
  let unavailableDescription: String?
  /// When an unread receipt is read again on its own after the reading limit resets.
  var deferredUntil: Date?
  /// The saved people on the receipt.
  var personIDs: Set<UUID> = []
  /// Whether anyone besides the owner was added without a saved person, and so may be one.
  var hasUnlinkedPeople = false
  /// The contacts of everyone on the receipt besides the owner.
  var contactIdentifiers: Set<String> = []

  /// The merchant's name, or "Receipt" when the receipt doesn't name one.
  var merchantTitle: String {
    (merchantName ?? "").merchantTitle
  }

  /// Whether `person` may be on the receipt, which only its split can confirm.
  func mayInclude(_ person: Person) -> Bool {
    hasUnlinkedPeople || personIDs.contains(person.id)
      || person.contactIdentifier.map(contactIdentifiers.contains) == true
  }

  /// A receipt whose stored file couldn't be read, dated by `date`.
  static func unavailable(id: UUID, date: Date, error: any Error) -> ReceiptSummary {
    ReceiptSummary(
      id: id,
      updatedAt: date,
      capturedAt: date,
      backgroundStyle: .blue,
      recognitionStatus: .failed,
      merchantName: nil,
      localDate: nil,
      total: nil,
      currency: nil,
      isUnavailable: true,
      unavailableDescription: error.localizedDescription)
  }

  /// A new receipt that is being read before storage lists it.
  static func reading(
    id: UUID,
    capturedAt: Date,
    backgroundStyle: ReceiptBackgroundStyle
  ) -> ReceiptSummary {
    ReceiptSummary(
      id: id,
      updatedAt: capturedAt,
      capturedAt: capturedAt,
      backgroundStyle: backgroundStyle,
      recognitionStatus: .pending,
      merchantName: nil,
      localDate: nil,
      total: nil,
      currency: nil,
      isUnavailable: false,
      unavailableDescription: nil)
  }
}

nonisolated extension ReceiptSummary {
  /// The summary of a stored `document`.
  /// The total the receipt shows. It's worked out like the open receipt's, since receipts saved
  /// before totals could be calculated stored zero for one that wasn't entered.
  private static func total(of document: ReceiptDocument) throws -> Money? {
    guard let receipt = document.receipt else { return nil }
    guard let state = try? ReceiptDraftPersistenceState(document: document) else {
      return try receipt.amounts.total.requiredMoney()
    }
    return ReceiptBalance(state.splitInput).total
  }

  init(_ document: ReceiptDocument) throws {
    self.init(
      id: document.id,
      updatedAt: document.updatedAt,
      capturedAt: document.scan.capturedAt,
      backgroundStyle: document.presentation.backgroundStyle,
      recognitionStatus: document.recognition.status,
      merchantName: document.receipt?.merchant.name,
      localDate: document.receipt?.transaction.localDate,
      total: try Self.total(of: document),
      currency: document.receipt?.currency,
      isUnavailable: false,
      unavailableDescription: nil,
      deferredUntil: document.recognition.status == .succeeded
        ? nil : document.recognition.deferredUntil,
      personIDs: document.split?.personIDs ?? [],
      hasUnlinkedPeople: document.split?.hasUnlinkedPeople ?? false,
      contactIdentifiers: Set(
        document.split?.participants.compactMap {
          $0.source.type == .contact ? $0.source.identifier : nil
        } ?? []))
  }
}

nonisolated struct DeletedReceiptSummary: Equatable, Identifiable, Sendable {
  let receipt: ReceiptSummary
  let deletedAt: Date

  /// How long a deleted receipt stays in Recently Deleted.
  static let retentionInterval: TimeInterval = 30 * 24 * 60 * 60

  var id: ReceiptSummary.ID { receipt.id }

  /// When the receipt is permanently deleted.
  var expiresAt: Date { deletedAt.addingTimeInterval(Self.retentionInterval) }
}

nonisolated extension String {
  /// This merchant's name as a receipt's title, or "Receipt" when it's blank.
  var merchantTitle: String {
    let merchant = trimmed
    return merchant.isEmpty ? "Receipt" : merchant
  }
}
