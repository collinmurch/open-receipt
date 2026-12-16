import Foundation
import ReceiptKit

public nonisolated struct Person: Codable, Equatable, Identifiable, Sendable {
  public struct PaymentMethods: Codable, Equatable, Sendable {
    public var defaultMethod: PaymentMethod?
    public var venmo: Venmo?
    public var cashApp: CashApp?
    public var iMessage: IMessage?

    public init(
      defaultMethod: PaymentMethod? = nil,
      venmo: Venmo? = nil,
      cashApp: CashApp? = nil,
      iMessage: IMessage? = nil
    ) {
      self.defaultMethod = defaultMethod
      self.venmo = venmo
      self.cashApp = cashApp
      self.iMessage = iMessage
    }

    public func destination(globalDefault: PaymentMethod) -> PaymentDestination? {
      switch defaultMethod ?? globalDefault {
      case .venmo:
        venmo.map { .venmo($0.recipient) }
      case .cashApp:
        cashApp.map(PaymentDestination.cashApp)
      case .iMessage:
        iMessage.map { .iMessage($0.recipient) }
      case .none:
        nil
      }
    }

    /// Trims what says where each method sends requests, and the "@" before a username and the
    /// "$" before a cashtag, removing any method left saying nothing.
    public mutating func normalize() {
      if var venmo {
        venmo.recipient.value =
          venmo.recipient.kind == .username
          ? Venmo.normalizedUsername(venmo.recipient.value)
          : venmo.recipient.value.trimmed
        venmo.customUsername = venmo.customUsername.map(Venmo.normalizedUsername)
        if venmo.customUsername?.isEmpty == true { venmo.customUsername = nil }
        self.venmo = venmo.recipient.value.isEmpty ? nil : venmo
      }
      if var cashApp {
        cashApp.cashtag = CashApp.normalizedCashtag(cashApp.cashtag)
        self.cashApp = cashApp.cashtag.isEmpty ? nil : cashApp
      }
      if var iMessage {
        iMessage.recipient.value = iMessage.recipient.value.trimmed
        self.iMessage = iMessage.recipient.value.isEmpty ? nil : iMessage
      }
    }

    /// The method chosen for this person, when nothing says where it sends requests.
    public var blankMethod: PaymentMethod? {
      switch defaultMethod {
      case .venmo: venmo == nil ? .venmo : nil
      case .cashApp: cashApp == nil ? .cashApp : nil
      case .iMessage: iMessage == nil ? .iMessage : nil
      case PaymentMethod.none?, nil: nil
      }
    }
  }

  public struct Venmo: Codable, Equatable, Sendable {
    public struct Recipient: Codable, Equatable, Hashable, Identifiable, Sendable {
      public enum Kind: String, Codable, Sendable {
        case phoneNumber
        case emailAddress
        case username
      }

      public var id: String { "\(kind.rawValue):\(value)" }

      public var kind: Kind
      public var value: String

      public init(kind: Kind, value: String) {
        self.kind = kind
        self.value = value
      }

      public var displayValue: String {
        switch kind {
        case .phoneNumber:
          USPhoneNumber.formatted(value) ?? value
        case .emailAddress:
          value
        case .username:
          value.hasPrefix("@") ? value : "@\(value)"
        }
      }

      public var normalizedUSPhoneNumber: String? {
        kind == .phoneNumber ? USPhoneNumber.digits(value) : nil
      }
    }

    public var recipient: Recipient
    public var customUsername: String? = nil

    public init(recipient: Recipient, customUsername: String? = nil) {
      self.recipient = recipient
      self.customUsername = customUsername
    }

    /// `value` without surrounding whitespace or a leading "@".
    public static func normalizedUsername(_ value: String) -> String {
      String(value.trimmed.trimmingPrefix("@"))
    }
  }

  public struct CashApp: Codable, Equatable, Sendable {
    public var cashtag: String

    public init(cashtag: String) {
      self.cashtag = cashtag
    }

    public var displayValue: String {
      "$\(Self.normalizedCashtag(cashtag))"
    }

    public static func normalizedCashtag(_ value: String) -> String {
      let trimmed = value.trimmed
      return String(trimmed.drop(while: { $0 == "$" }))
    }
  }

  public struct IMessage: Codable, Equatable, Sendable {
    public struct Recipient: Codable, Equatable, Hashable, Identifiable, Sendable {
      public enum Kind: String, Codable, Sendable {
        case phoneNumber
        case emailAddress
        case custom
      }

      public var id: String { "\(kind.rawValue):\(value)" }

      public var kind: Kind
      public var value: String

      public init(kind: Kind, value: String) {
        self.kind = kind
        self.value = value
      }

      public var displayValue: String {
        guard kind != .emailAddress, !value.contains("@") else { return value }
        return USPhoneNumber.formatted(value) ?? value
      }
    }

    public var recipient: Recipient

    public init(recipient: Recipient) {
      self.recipient = recipient
    }
  }

  public let id: UUID
  public let createdAt: Date
  public var updatedAt: Date
  public var lastIncludedAt: Date
  public var displayName: String
  public var contactIdentifier: String?
  public var paymentMethods: PaymentMethods

  public init(
    id: UUID,
    createdAt: Date,
    updatedAt: Date,
    lastIncludedAt: Date,
    displayName: String,
    contactIdentifier: String? = nil,
    paymentMethods: PaymentMethods
  ) {
    self.id = id
    self.createdAt = createdAt
    self.updatedAt = updatedAt
    self.lastIncludedAt = lastIncludedAt
    self.displayName = displayName
    self.contactIdentifier = contactIdentifier
    self.paymentMethods = paymentMethods
  }

  /// The order people are listed in: most recently included first, then by name.
  public static func sortsBefore(_ lhs: Person, _ rhs: Person) -> Bool {
    if lhs.lastIncludedAt != rhs.lastIncludedAt {
      return lhs.lastIncludedAt > rhs.lastIncludedAt
    }
    return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
  }

  /// Whether this person is the contact `identifier` names. A person without a contact never is.
  public func isContact(_ identifier: String?) -> Bool {
    contactIdentifier != nil && contactIdentifier == identifier
  }
}

nonisolated extension Person.Venmo {
  public init(username: String) {
    self.init(recipient: Recipient(kind: .username, value: username), customUsername: username)
  }
}

nonisolated extension [Person] {
  /// The saved person `participant` is: the one it links to, else the one for its contact, so a
  /// contact deleted and saved again keeps its receipts. Participants linked to no one, as receipts
  /// split before people were saved are, fall back to a unique name.
  public func person(for participant: ReceiptParticipant) -> Person? {
    if let personID = participant.personID,
      let person = first(where: { $0.id == personID })
    {
      return person
    }

    if case .contact(let identifier) = participant.source,
      let contact = first(where: { $0.isContact(identifier) })
    {
      return contact
    }

    guard participant.personID == nil else { return nil }

    let matches = filter {
      $0.displayName.localizedCaseInsensitiveCompare(participant.displayName) == .orderedSame
    }
    return matches.count == 1 ? matches[0] : nil
  }
}

/// The contact that represents the person using the app. New receipts start with it.
public nonisolated struct ReceiptOwner: Codable, Equatable, Sendable {
  public var contactIdentifier: String
  public var displayName: String

  public init(contactIdentifier: String, displayName: String) {
    self.contactIdentifier = contactIdentifier
    self.displayName = displayName
  }
}
