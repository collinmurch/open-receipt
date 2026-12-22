import Foundation
import ReceiptKit
import SplitKit

/// A receipt a saved person is on, with who owes whom on it.
nonisolated struct PersonReceipt: Identifiable, Sendable {
  /// How a receipt leaves the person using the app and someone on it.
  enum Standing: Equatable, Sendable {
    /// They owe the person using the app, who paid.
    case owesYou(Money)
    /// The person using the app owes them, as when they paid.
    case youOwe(Money)
    /// Their share of a receipt that someone else, named `payer`, paid.
    case owesPayer(Money, payer: String)

    /// What `amount` they owe the person using the app comes to, the other way when negative.
    fileprivate static func owed(_ amount: Money) -> Standing {
      amount < 0 ? .youOwe(-amount) : .owesYou(amount)
    }
  }

  let summary: ReceiptSummary
  let document: ReceiptDocument
  /// Who owes whom, or `nil` while unassigned items keep shares from being final.
  let standing: Standing?
  let currency: String

  var id: ReceiptSummary.ID { summary.id }

  /// The receipt as `person` is on it, or `nil` when they aren't on it. Participants are matched
  /// against `people`, and everything they owe on it adds up.
  static func make(
    summary: ReceiptSummary,
    document: ReceiptDocument,
    person: Person,
    people: [Person]
  ) -> PersonReceipt? {
    guard let draft = try? ReceiptDraft(document: document, preferences: .current()) else {
      return nil
    }
    let calculation = draft.splitCalculation
    let shares = calculation.participantShares.filter {
      !$0.participant.source.isCurrentUser
        && people.person(for: $0.participant)?.id == person.id
    }
    guard !shares.isEmpty else { return nil }
    let currency = draft.displayCurrency
    func amount(_ shares: [ReceiptParticipantShare]) -> Money {
      ReceiptCurrency.amount(minorUnits: shares.reduce(0) { $0 + $1.units }, code: currency)
    }
    let standing: Standing =
      if let payer = draft.otherPayer {
        if shares.contains(where: { $0.id == payer.id }) {
          .owed(-amount(calculation.participantShares.filter(\.participant.source.isCurrentUser)))
        } else {
          .owesPayer(amount(shares), payer: payer.displayName)
        }
      } else {
        .owed(amount(shares))
      }
    return PersonReceipt(
      summary: summary,
      document: document,
      standing: calculation.unassignedItemCount == 0 ? standing : nil,
      currency: currency)
  }

  /// The read receipts in `summaries` that `person` is on, in the same order. Only receipts the
  /// summaries say they may be on are loaded, and their splits are worked out off the main actor.
  @concurrent static func load(
    for person: Person,
    in summaries: [ReceiptSummary],
    people: [Person],
    storage: ReceiptStorageClient
  ) async -> [PersonReceipt] {
    var receipts: [PersonReceipt] = []
    for summary in summaries
    where summary.recognitionStatus == .succeeded && !summary.isUnavailable
      && summary.mayInclude(person)
    {
      guard let document = try? await storage.load(summary.id),
        let receipt = make(summary: summary, document: document, person: person, people: people)
      else { continue }
      receipts.append(receipt)
    }
    return receipts
  }
}
