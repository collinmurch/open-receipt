import Foundation
import ReceiptKit
import SplitKit

/// A receipt a saved person is on, with what they owe on it.
nonisolated struct PersonReceipt: Identifiable, Sendable {
  let summary: ReceiptSummary
  let document: ReceiptDocument
  /// The person's share, or `nil` while unassigned items keep it from being final.
  let owed: Money?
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
    return PersonReceipt(
      summary: summary,
      document: document,
      owed: calculation.unassignedItemCount == 0
        ? ReceiptCurrency.amount(
          minorUnits: shares.reduce(0) { $0 + $1.units }, code: draft.displayCurrency)
        : nil,
      currency: draft.displayCurrency)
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
