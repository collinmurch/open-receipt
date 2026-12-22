import Foundation
import ReceiptKit

public nonisolated struct ReceiptDraftItem: Identifiable, Equatable, Sendable {
  /// The item a split item was split from. Every part of one split shares it, whatever they're
  /// renamed to, so they can be put back together.
  public struct SplitOrigin: Equatable, Sendable {
    /// The original item's identifier, which the recombined item takes back.
    public let id: UUID
    public let description: String
  }

  public let id: UUID
  public var description: String
  public var quantity: Double
  public var lineTotal: Money
  public var participantIDs: Set<ReceiptParticipant.ID>
  public var splitOrigin: SplitOrigin?

  public init(item: ReceiptItem) {
    id = UUID()
    description = item.description
    quantity = item.quantity
    lineTotal = item.lineTotal
    participantIDs = []
    splitOrigin = nil
  }

  public init(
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

public nonisolated struct ReceiptParticipant: Identifiable, Equatable, Sendable {
  public enum Source: Equatable, Sendable {
    case currentUser(contactIdentifier: String?)
    case contact(identifier: String)
    case manual

    public var isCurrentUser: Bool {
      if case .currentUser = self { return true }
      return false
    }

    public var contactIdentifier: String? {
      switch self {
      case .currentUser(let identifier): identifier
      case .contact(let identifier): identifier
      case .manual: nil
      }
    }
  }

  public let id: UUID
  public let personID: UUID?
  public var source: Source
  public var displayName: String
  public var lastRequestedAt: Date?
  /// When the person using the app last opened a payment to them, which doesn't say it was sent.
  public var lastPaidAt: Date?

  public init(
    id: UUID,
    personID: UUID? = nil,
    source: Source,
    displayName: String,
    lastRequestedAt: Date? = nil,
    lastPaidAt: Date? = nil
  ) {
    self.id = id
    self.personID = personID
    self.source = source
    self.displayName = displayName
    self.lastRequestedAt = lastRequestedAt
    self.lastPaidAt = lastPaidAt
  }

  public static let defaultCurrentUserName = "Me"

  public static func currentUser(owner: ReceiptOwner? = nil) -> ReceiptParticipant {
    ReceiptParticipant(
      id: UUID(),
      source: .currentUser(contactIdentifier: owner?.contactIdentifier),
      displayName: owner?.displayName ?? defaultCurrentUserName)
  }
}
