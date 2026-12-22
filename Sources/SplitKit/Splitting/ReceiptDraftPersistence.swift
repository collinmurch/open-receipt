import Foundation
import ReceiptKit

/// How a draft is stored: `ReceiptDraft(document:)` reads one, and `updating(from:at:)` writes
/// one back. These are the only two places the stored shape and the draft meet.
nonisolated extension ReceiptDocument {
  /// This document with `draft`'s values, as saved at `date`. Saving an unchanged draft at the
  /// document's own `updatedAt` gives back an equal document, which is how a save is skipped.
  public func updating(from draft: ReceiptDraft, at date: Date = Date()) -> ReceiptDocument {
    var document = self
    document.schemaVersion = ReceiptDocument.currentSchemaVersion
    document.updatedAt = date
    document.presentation.backgroundStyle = draft.backgroundStyle
    document.presentation.isCompleted = draft.isCompleted
    document.presentation.unconfirmedAdjustments =
      draft.unconfirmedAdjustments.isEmpty ? nil : draft.unconfirmedAdjustments
    document.recognition.status = .succeeded
    document.recognition.lastAttemptedAt = document.recognition.lastAttemptedAt ?? date
    document.recognition.completedAt = document.recognition.completedAt ?? date
    document.recognition.failureMessage = nil
    document.recognition.deferredUntil = nil
    let balance = draft.balance
    document.receipt = Receipt(
      merchant: Merchant(name: draft.merchantName),
      transaction: Transaction(localDate: draft.date),
      currency: draft.currency,
      items: draft.items.map(Item.init),
      amounts: Amounts(
        subtotal: DecimalString(balance.subtotal),
        adjustments: ReceiptTotalAdjustment.allCases.compactMap { kind in
          guard draft.adjustments.contains(kind) else { return nil }
          return Adjustment(
            id: kind.rawValue,
            kind: kind,
            label: kind.title,
            amount: DecimalString(draft.adjustments.signedAmount(of: kind)))
        },
        total: DecimalString(balance.total),
        calculated: CalculatedAmount.of(balance)),
      payment: draft.payment.map(Payment.init))
    document.split = Split(
      adjustmentMethod: draft.adjustmentSplitMethod,
      adjustmentOrder: draft.adjustmentOrder,
      tipPercentage: draft.adjustments.contains(.tip) ? draft.tipPercentage ?? 0 : nil,
      savingsPercentage: draft.adjustments.contains(.savings)
        ? draft.savingsPercentageChoice : nil,
      participants: draft.participants.map(Participant.init),
      itemAssignments: draft.items.map {
        ItemAssignment(
          itemID: $0.id,
          participantIDs: $0.participantIDs.sorted { $0.uuidString < $1.uuidString })
      },
      payerID: draft.payerID)
    return document
  }
}

nonisolated extension ReceiptDocument.Amounts {
  /// The subtotal or total when it was entered, or `nil` when it's calculated. A zero amount is
  /// calculated, which is how receipts saved before amounts could be calculated mark one.
  public func entered(_ kind: ReceiptDocument.CalculatedAmount) throws -> Money? {
    let amount = try (kind == .subtotal ? subtotal : total).requiredMoney()
    return calculated?.contains(kind) == true || amount == 0 ? nil : amount
  }
}

nonisolated extension ReceiptDocument.CalculatedAmount {
  /// The amounts `balance` calculates rather than reads, or `nil` when there are none.
  fileprivate static func of(_ balance: ReceiptBalance) -> [Self]? {
    let calculated: [Self] =
      (balance.printedSubtotal == nil ? [.subtotal] : [])
      + (balance.printedTotal == nil ? [.total] : [])
    return calculated.isEmpty ? nil : calculated
  }
}

nonisolated extension ReceiptDraftItem {
  /// The item `item` stores, shared by `participantIDs`.
  public init(_ item: ReceiptDocument.Item, participantIDs: Set<ReceiptParticipant.ID>) throws {
    self.init(
      id: item.id,
      description: item.description,
      quantity: try item.quantity.requiredDouble(),
      lineTotal: try item.lineTotal.requiredMoney(),
      participantIDs: participantIDs,
      splitOrigin: item.splitFrom.map { SplitOrigin(id: $0.itemID, description: $0.description) })
  }
}

nonisolated extension ReceiptDocument.Item {
  fileprivate init(_ item: ReceiptDraftItem) {
    self.init(
      id: item.id,
      description: item.description,
      quantity: DecimalString(item.quantity),
      lineTotal: DecimalString(item.lineTotal),
      splitFrom: item.splitOrigin.map {
        ReceiptDocument.SplitOrigin(itemID: $0.id, description: $0.description)
      })
  }
}

nonisolated extension ReceiptParticipant {
  public init(_ participant: ReceiptDocument.Participant) {
    self.init(
      id: participant.id,
      personID: participant.personID,
      source: Source(participant.source),
      displayName: participant.displayName,
      lastRequestedAt: participant.lastRequestedAt,
      lastPaidAt: participant.lastPaidAt)
  }
}

nonisolated extension ReceiptDocument.Participant {
  fileprivate init(_ participant: ReceiptParticipant) {
    self.init(
      id: participant.id,
      personID: participant.personID,
      displayName: participant.displayName,
      source: ReceiptDocument.ParticipantSource(participant.source),
      lastRequestedAt: participant.lastRequestedAt,
      lastPaidAt: participant.lastPaidAt)
  }
}

nonisolated extension ReceiptParticipant.Source {
  public init(_ source: ReceiptDocument.ParticipantSource) {
    switch source.type {
    case .currentUser: self = .currentUser(contactIdentifier: source.identifier)
    case .contact: self = .contact(identifier: source.identifier ?? "")
    case .manual: self = .manual
    }
  }
}

nonisolated extension ReceiptDocument.ParticipantSource {
  fileprivate init(_ source: ReceiptParticipant.Source) {
    switch source {
    case .currentUser(let identifier): self.init(type: .currentUser, identifier: identifier)
    case .contact(let identifier): self.init(type: .contact, identifier: identifier)
    case .manual: self.init(type: .manual, identifier: nil)
    }
  }
}

nonisolated extension ReceiptPayment {
  public init(_ payment: ReceiptDocument.Payment) {
    self.init(method: payment.method, last4: payment.lastFour, authCode: payment.authorizationCode)
  }
}

nonisolated extension ReceiptDocument.Payment {
  fileprivate init(_ payment: ReceiptPayment) {
    self.init(method: payment.method, lastFour: payment.last4, authorizationCode: payment.authCode)
  }
}
