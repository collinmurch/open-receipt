import Foundation
import ReceiptKit

nonisolated struct ReceiptDraftItem: Identifiable, Equatable, Sendable {
  /// The item a split item was split from. Every part of one split shares it, whatever they're
  /// renamed to, so they can be put back together.
  struct SplitOrigin: Equatable, Sendable {
    /// The original item's identifier, which the recombined item takes back.
    let id: UUID
    let description: String
  }

  let id: UUID
  var description: String
  var quantity: Double
  var lineTotal: Money
  var participantIDs: Set<ReceiptParticipant.ID>
  var splitOrigin: SplitOrigin?

  init(item: ReceiptItem) {
    id = UUID()
    description = item.description
    quantity = item.quantity
    lineTotal = item.lineTotal
    participantIDs = []
    splitOrigin = nil
  }

  init(
    id: UUID,
    description: String,
    quantity: Double,
    lineTotal: Money,
    participantIDs: Set<ReceiptParticipant.ID>,
    splitOrigin: SplitOrigin? = nil
  ) {
    self.id = id
    self.description = description
    self.quantity = quantity
    self.lineTotal = lineTotal
    self.participantIDs = participantIDs
    self.splitOrigin = splitOrigin
  }
}

nonisolated struct ReceiptParticipant: Identifiable, Equatable, Sendable {
  enum Source: Equatable, Sendable {
    case currentUser(contactIdentifier: String?)
    case contact(identifier: String)
    case manual

    var isCurrentUser: Bool {
      if case .currentUser = self { return true }
      return false
    }

    var contactIdentifier: String? {
      switch self {
      case .currentUser(let identifier): identifier
      case .contact(let identifier): identifier
      case .manual: nil
      }
    }
  }

  let id: UUID
  let personID: UUID?
  var source: Source
  var displayName: String
  var lastRequestedAt: Date?

  init(
    id: UUID,
    personID: UUID? = nil,
    source: Source,
    displayName: String,
    lastRequestedAt: Date? = nil
  ) {
    self.id = id
    self.personID = personID
    self.source = source
    self.displayName = displayName
    self.lastRequestedAt = lastRequestedAt
  }

  static let defaultCurrentUserName = "Me"

  static func currentUser(owner: ReceiptOwner? = nil) -> ReceiptParticipant {
    ReceiptParticipant(
      id: UUID(),
      source: .currentUser(contactIdentifier: owner?.contactIdentifier),
      displayName: owner?.displayName ?? defaultCurrentUserName)
  }
}
