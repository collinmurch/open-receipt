import Foundation
import ReceiptKit

public nonisolated struct ReceiptDocument: Codable, Equatable, Identifiable, Sendable {
  public static let currentSchemaVersion = 4

  public var schemaVersion: Int
  public let id: UUID
  public let createdAt: Date
  public var updatedAt: Date
  public var presentation: Presentation
  public var scan: Scan
  public var recognition: Recognition
  public var receipt: Receipt?
  public var split: Split?

  /// A receipt of `scan`, stored with its `pages` and waiting to be read.
  public static func unread(
    _ scan: ReceiptScan, pages: [Page], backgroundStyle: ReceiptBackgroundStyle,
    at date: Date = Date()
  ) -> ReceiptDocument {
    ReceiptDocument(
      schemaVersion: currentSchemaVersion,
      id: scan.id,
      createdAt: date,
      updatedAt: date,
      presentation: Presentation(backgroundStyle: backgroundStyle),
      scan: Scan(capturedAt: scan.capturedAt, source: scan.source, pages: pages),
      recognition: Recognition(status: .pending, contractVersion: ReceiptModelContract.version),
      receipt: nil,
      split: nil)
  }

  /// A receipt with no pages, to be entered by hand: nothing on it yet but the person using the
  /// app, split by `adjustmentMethod`.
  public static func blank(
    id: UUID, backgroundStyle: ReceiptBackgroundStyle, currency: String,
    adjustmentMethod: ReceiptAdjustmentSplitMethod, at date: Date = Date()
  ) -> ReceiptDocument {
    ReceiptDocument(
      schemaVersion: currentSchemaVersion,
      id: id,
      createdAt: date,
      updatedAt: date,
      presentation: Presentation(backgroundStyle: backgroundStyle),
      scan: Scan(capturedAt: date, source: .manual, pages: []),
      recognition: Recognition(
        status: .succeeded, contractVersion: ReceiptModelContract.version, completedAt: date),
      receipt: Receipt(
        merchant: Merchant(name: ""),
        transaction: Transaction(localDate: ""),
        currency: currency,
        items: [],
        amounts: Amounts(
          subtotal: DecimalString(Money.zero), adjustments: [], total: DecimalString(Money.zero)),
        payment: nil),
      split: Split(
        adjustmentMethod: adjustmentMethod,
        participants: [
          Participant(
            id: UUID(),
            displayName: ReceiptParticipant.defaultCurrentUserName,
            source: ParticipantSource(type: .currentUser, identifier: nil))
        ],
        itemAssignments: []))
  }

  /// Whether pages were added or removed since the receipt values were recognized.
  public var needsRescan: Bool {
    !scan.pages.isEmpty && Set(scan.pages.map(\.id)) != Set(recognition.pageIDs)
  }

  public struct Presentation: Codable, Equatable, Sendable {
    public var backgroundStyle: ReceiptBackgroundStyle
    public var isCompleted = false
    /// The tax and tip a read didn't find, which the receipt asks about when it opens. Absent
    /// when there's nothing to ask, as in receipts saved before reads asked.
    public var unconfirmedAdjustments: [ReceiptTotalAdjustment]? = nil
  }

  public struct Scan: Codable, Equatable, Sendable {
    public let capturedAt: Date
    public let source: ReceiptScan.Source
    public var pages: [Page]
  }

  public struct Page: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let file: String
    public let mediaType: String

    public init(id: UUID, file: String, mediaType: String) {
      self.id = id
      self.file = file
      self.mediaType = mediaType
    }
  }

  public struct Recognition: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
      case pending
      case succeeded
      case failed
    }

    public var status: Status
    public var contractVersion: Int
    public var lastAttemptedAt: Date? = nil
    public var completedAt: Date? = nil
    public var failureMessage: String? = nil
    /// The scan pages the current receipt values were recognized from.
    public var pageIDs: [UUID] = []
    /// When a read that stopped at the reading limit starts again on its own.
    public var deferredUntil: Date?

    public enum CodingKeys: String, CodingKey {
      case status
      case contractVersion
      case lastAttemptedAt
      case completedAt
      case failureMessage
      case pageIDs = "pageIds"
      case deferredUntil
    }
  }

  public struct Receipt: Codable, Equatable, Sendable {
    public var merchant: Merchant
    public var transaction: Transaction
    public var currency: String
    public var items: [Item]
    public var amounts: Amounts
    public var payment: Payment?
  }

  public struct Merchant: Codable, Equatable, Sendable {
    public var name: String
  }

  public struct Transaction: Codable, Equatable, Sendable {
    public var localDate: String
  }

  public struct Item: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var description: String
    public var quantity: DecimalString
    public var lineTotal: DecimalString
    /// The item this one was split from. Absent for an item that wasn't split, and in receipts
    /// saved before splits could be recombined.
    public var splitFrom: SplitOrigin? = nil
  }

  public struct SplitOrigin: Codable, Equatable, Sendable {
    public let itemID: UUID
    public let description: String

    public enum CodingKeys: String, CodingKey {
      case itemID = "itemId"
      case description
    }
  }

  public struct Amounts: Codable, Equatable, Sendable {
    /// The subtotal the receipt shows, whether it's entered or calculated.
    public var subtotal: DecimalString
    public var adjustments: [Adjustment]
    /// The total the receipt shows, whether it's entered or calculated.
    public var total: DecimalString
    /// The amounts worked out from the others rather than printed or entered. Absent when there
    /// are none, and in receipts saved before amounts could be calculated, where a zero amount
    /// is calculated.
    public var calculated: [CalculatedAmount]? = nil
  }

  public enum CalculatedAmount: String, Codable, Sendable {
    case subtotal
    case total
  }

  public struct Adjustment: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let kind: ReceiptTotalAdjustment
    public var label: String
    public var amount: DecimalString
  }

  public struct Payment: Codable, Equatable, Sendable {
    public var method: String?
    public var lastFour: String?
    public var authorizationCode: String?
  }

  public struct Split: Codable, Equatable, Sendable {
    public var adjustmentMethod: ReceiptAdjustmentSplitMethod
    /// The order tax, tip, and savings are listed in. Absent in receipts saved before they could
    /// be reordered.
    public var adjustmentOrder: [ReceiptTotalAdjustment]? = nil
    /// The percentage of its base the tip was chosen as, or 0 for a tip entered as an amount or
    /// read from the receipt. Absent without a tip, and in receipts saved before tips followed
    /// their base.
    public var tipPercentage: Int? = nil
    /// The percentage of the subtotal the savings were entered as, which they follow. Absent for
    /// savings entered as an amount or read from the receipt.
    public var savingsPercentage: Double? = nil
    public var participants: [Participant]
    public var itemAssignments: [ItemAssignment]
    /// The participant who paid. Absent when the person using the app did, and in receipts saved
    /// before anyone else could.
    public var payerID: UUID? = nil

    public enum CodingKeys: String, CodingKey {
      case adjustmentMethod
      case adjustmentOrder
      case tipPercentage
      case savingsPercentage
      case participants
      case itemAssignments
      case payerID = "payerId"
    }

    /// The saved people on the receipt.
    public var personIDs: Set<UUID> {
      Set(participants.compactMap(\.personID))
    }

    /// Whether anyone besides the owner was added without a saved person, as receipts split before
    /// people were saved were.
    public var hasUnlinkedPeople: Bool {
      participants.contains { $0.personID == nil && $0.source.type != .currentUser }
    }
  }

  public struct Participant: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var personID: UUID? = nil
    public var displayName: String
    public let source: ParticipantSource
    public var lastRequestedAt: Date? = nil
    /// When the person using the app last opened a payment to them.
    public var lastPaidAt: Date? = nil

    public enum CodingKeys: String, CodingKey {
      case id
      case personID = "personId"
      case displayName
      case source
      case lastRequestedAt
      case lastPaidAt
    }
  }

  public struct ParticipantSource: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
      case currentUser
      case contact
      case manual
    }

    public let type: Kind
    public let identifier: String?
  }

  public struct ItemAssignment: Codable, Equatable, Sendable {
    public let itemID: UUID
    public var participantIDs: [UUID]

    public enum CodingKeys: String, CodingKey {
      case itemID = "itemId"
      case participantIDs = "participantIds"
    }
  }
}

public nonisolated struct DecimalString: Codable, Equatable, Sendable {
  public let value: String

  /// `value` in plain decimal notation, such as "0.00001" rather than "1e-05", with the fewest
  /// digits that read back as exactly `value`.
  public init(_ value: Double) {
    self.value = Self.plainNotation(String(value))
  }

  public init(_ amount: Money) {
    value = amount.description
  }

  /// The number the string writes, throwing when it isn't a finite decimal.
  func requiredDouble() throws -> Double {
    guard let number = Double(value), number.isFinite else {
      throw ReceiptDocumentError.invalidDecimal(value)
    }
    return number
  }

  /// The amount the string writes, throwing when it isn't a finite decimal.
  public func requiredMoney() throws -> Money {
    guard let amount = Money(value) else { throw ReceiptDocumentError.invalidDecimal(value) }
    return amount
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    let value = try container.decode(String.self)
    guard let number = Double(value), number.isFinite else {
      throw DecodingError.dataCorruptedError(
        in: container,
        debugDescription: "Expected a finite decimal string.")
    }
    self.value = value
  }

  public func encode(to encoder: any Encoder) throws {
    guard let number = Double(value), number.isFinite else {
      throw EncodingError.invalidValue(
        value,
        EncodingError.Context(
          codingPath: encoder.codingPath,
          debugDescription: "Expected a finite decimal string."))
    }
    var container = encoder.singleValueContainer()
    try container.encode(value)
  }

  /// `number` with any exponent written out as digits, such as "-0.0000325" for "-3.25e-05".
  private static func plainNotation(_ number: String) -> String {
    guard let exponentIndex = number.firstIndex(of: "e"),
      let exponent = Int(number[number.index(after: exponentIndex)...])
    else { return number }
    let mantissa = number[..<exponentIndex]
    let sign = mantissa.hasPrefix("-") ? "-" : ""
    let unsigned = mantissa.drop { $0 == "-" }
    let digits = unsigned.filter { $0 != "." }
    let point = unsigned.prefix { $0 != "." }.count + exponent
    if point <= 0 {
      return sign + "0." + String(repeating: "0", count: -point) + digits
    }
    if point >= digits.count {
      return sign + digits + String(repeating: "0", count: point - digits.count)
    }
    return sign + digits.prefix(point) + "." + digits.dropFirst(point)
  }
}

public nonisolated enum ReceiptDocumentError: Error, LocalizedError, Equatable {
  case unsupportedSchemaVersion(Int)
  case missingReceipt
  case invalidDecimal(String)
  case invalidPagePath(String)

  public var errorDescription: String? {
    switch self {
    case .unsupportedSchemaVersion(let version) where version < ReceiptDocument.currentSchemaVersion:
      "This receipt was saved by an older version of Open Receipt and can no longer be opened."
    case .unsupportedSchemaVersion(let version):
      "Receipt schema version \(version) is not supported."
    case .missingReceipt:
      "The saved receipt does not contain parsed receipt data."
    case .invalidDecimal(let value):
      "The saved receipt contains an invalid decimal value: \(value)."
    case .invalidPagePath(let path):
      "The saved receipt contains an invalid photo path: \(path)."
    }
  }
}
