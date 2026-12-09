import Foundation
import ReceiptKit

nonisolated struct ReceiptDocument: Codable, Equatable, Identifiable, Sendable {
  static let currentSchemaVersion = 4

  var schemaVersion: Int
  let id: UUID
  let createdAt: Date
  var updatedAt: Date
  var presentation: Presentation
  var scan: Scan
  var recognition: Recognition
  var receipt: Receipt?
  var split: Split?

  /// Whether pages were added or removed since the receipt values were recognized.
  var needsRescan: Bool {
    !scan.pages.isEmpty && Set(scan.pages.map(\.id)) != Set(recognition.pageIDs)
  }

  struct Presentation: Codable, Equatable, Sendable {
    var backgroundStyle: ReceiptBackgroundStyle
    var isCompleted = false
    /// The tax and tip a read didn't find, which the receipt asks about when it opens. Absent
    /// when there's nothing to ask, as in receipts saved before reads asked.
    var unconfirmedAdjustments: [ReceiptTotalAdjustment]? = nil
  }

  struct Scan: Codable, Equatable, Sendable {
    let capturedAt: Date
    let source: ReceiptScan.Source
    var pages: [Page]
  }

  struct Page: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let file: String
    let mediaType: String
  }

  struct Recognition: Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable {
      case pending
      case succeeded
      case failed
    }

    var status: Status
    var contractVersion: Int
    var lastAttemptedAt: Date? = nil
    var completedAt: Date? = nil
    var failureMessage: String? = nil
    /// The scan pages the current receipt values were recognized from.
    var pageIDs: [UUID] = []
    /// When a read that stopped at the reading limit starts again on its own.
    var deferredUntil: Date?

    enum CodingKeys: String, CodingKey {
      case status
      case contractVersion
      case lastAttemptedAt
      case completedAt
      case failureMessage
      case pageIDs = "pageIds"
      case deferredUntil
    }
  }

  struct Receipt: Codable, Equatable, Sendable {
    var merchant: Merchant
    var transaction: Transaction
    var currency: String
    var items: [Item]
    var amounts: Amounts
    var payment: Payment?
  }

  struct Merchant: Codable, Equatable, Sendable {
    var name: String
  }

  struct Transaction: Codable, Equatable, Sendable {
    var localDate: String
  }

  struct Item: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var description: String
    var quantity: DecimalString
    var lineTotal: DecimalString
    /// The item this one was split from. Absent for an item that wasn't split, and in receipts
    /// saved before splits could be recombined.
    var splitFrom: SplitOrigin? = nil
  }

  struct SplitOrigin: Codable, Equatable, Sendable {
    let itemID: UUID
    let description: String

    enum CodingKeys: String, CodingKey {
      case itemID = "itemId"
      case description
    }
  }

  struct Amounts: Codable, Equatable, Sendable {
    /// The subtotal the receipt shows, whether it's entered or calculated.
    var subtotal: DecimalString
    var adjustments: [Adjustment]
    /// The total the receipt shows, whether it's entered or calculated.
    var total: DecimalString
    /// The amounts worked out from the others rather than printed or entered. Absent when there
    /// are none, and in receipts saved before amounts could be calculated, where a zero amount
    /// is calculated.
    var calculated: [CalculatedAmount]? = nil
  }

  enum CalculatedAmount: String, Codable, Sendable {
    case subtotal
    case total
  }

  struct Adjustment: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let kind: ReceiptTotalAdjustment
    var label: String
    var amount: DecimalString
  }

  struct Payment: Codable, Equatable, Sendable {
    var method: String?
    var lastFour: String?
    var authorizationCode: String?
  }

  struct Split: Codable, Equatable, Sendable {
    var adjustmentMethod: ReceiptAdjustmentSplitMethod
    /// The order tax, tip, and savings are listed in. Absent in receipts saved before they could
    /// be reordered.
    var adjustmentOrder: [ReceiptTotalAdjustment]? = nil
    /// The percentage of its base the tip was chosen as, or 0 for a tip entered as an amount or
    /// read from the receipt. Absent without a tip, and in receipts saved before tips followed
    /// their base.
    var tipPercentage: Int? = nil
    /// The percentage of the subtotal the savings were entered as, which they follow. Absent for
    /// savings entered as an amount or read from the receipt.
    var savingsPercentage: Double? = nil
    var participants: [Participant]
    var itemAssignments: [ItemAssignment]

    /// The saved people on the receipt.
    var personIDs: Set<UUID> {
      Set(participants.compactMap(\.personID))
    }

    /// Whether anyone besides the owner was added without a saved person, as receipts split before
    /// people were saved were.
    var hasUnlinkedPeople: Bool {
      participants.contains { $0.personID == nil && $0.source.type != .currentUser }
    }
  }

  struct Participant: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var personID: UUID? = nil
    var displayName: String
    let source: ParticipantSource
    var lastRequestedAt: Date? = nil

    enum CodingKeys: String, CodingKey {
      case id
      case personID = "personId"
      case displayName
      case source
      case lastRequestedAt
    }
  }

  struct ParticipantSource: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
      case currentUser
      case contact
      case manual
    }

    let type: Kind
    let identifier: String?
  }

  struct ItemAssignment: Codable, Equatable, Sendable {
    let itemID: UUID
    var participantIDs: [UUID]

    enum CodingKeys: String, CodingKey {
      case itemID = "itemId"
      case participantIDs = "participantIds"
    }
  }
}

nonisolated struct DecimalString: Codable, Equatable, Sendable {
  let value: String

  /// `value` in plain decimal notation, such as "0.00001" rather than "1e-05", with the fewest
  /// digits that read back as exactly `value`.
  init(_ value: Double) {
    self.value = Self.plainNotation(String(value))
  }

  init(_ amount: Money) {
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
  func requiredMoney() throws -> Money {
    guard let amount = Money(value) else { throw ReceiptDocumentError.invalidDecimal(value) }
    return amount
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let value = try container.decode(String.self)
    guard let number = Double(value), number.isFinite else {
      throw DecodingError.dataCorruptedError(
        in: container,
        debugDescription: "Expected a finite decimal string.")
    }
    self.value = value
  }

  func encode(to encoder: Encoder) throws {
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

nonisolated enum ReceiptDocumentError: Error, LocalizedError, Equatable {
  case unsupportedSchemaVersion(Int)
  case missingReceipt
  case invalidDecimal(String)
  case invalidPagePath(String)

  var errorDescription: String? {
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
