import Foundation
import ReceiptKit

nonisolated struct ReceiptDraftPersistenceState {
  let id: UUID
  let backgroundStyle: ReceiptBackgroundStyle
  let merchantName: String
  let date: String
  /// The entered subtotal, or `nil` when it's calculated.
  let subtotal: Money?
  let adjustments: ReceiptTotalAdjustments
  /// The entered total, or `nil` when it's calculated.
  let total: Money?
  let currency: String
  let payment: ReceiptPayment?
  let items: [ReceiptDraftItem]
  let adjustmentSplitMethod: ReceiptAdjustmentSplitMethod
  let adjustmentOrder: [ReceiptTotalAdjustment]
  let tipPercentage: Int?
  /// Whether the tip was saved before tips could follow a percentage, so whether it was chosen
  /// as one is unknown.
  let isTipPercentageUnknown: Bool
  /// The percentage of the subtotal the savings follow, or `nil` for an amount.
  let savingsPercentage: Double?
  let isCompleted: Bool
  let unconfirmedAdjustments: [ReceiptTotalAdjustment]
  let participants: [ReceiptParticipant]

  init(document: ReceiptDocument) throws {
    guard let receipt = document.receipt, let split = document.split else {
      throw ReceiptDocumentError.missingReceipt
    }

    id = document.id
    backgroundStyle = document.presentation.backgroundStyle
    merchantName = receipt.merchant.name
    date = receipt.transaction.localDate
    subtotal = try receipt.amounts.entered(.subtotal, receipt.amounts.subtotal)
    var loadedAdjustments = ReceiptTotalAdjustments()
    for adjustment in receipt.amounts.adjustments {
      loadedAdjustments[adjustment.kind] = adjustment.kind.signed(
        try adjustment.amount.requiredMoney())
    }
    adjustments = loadedAdjustments
    total = try receipt.amounts.entered(.total, receipt.amounts.total)
    currency = receipt.currency
    payment = receipt.payment.map {
      ReceiptPayment(
        method: $0.method,
        last4: $0.lastFour,
        authCode: $0.authorizationCode)
    }
    let assignments = Dictionary(
      uniqueKeysWithValues: split.itemAssignments.map {
        ($0.itemID, Set($0.participantIDs))
      })
    items = try receipt.items.map { item in
      ReceiptDraftItem(
        id: item.id,
        description: item.description,
        quantity: try item.quantity.requiredDouble(),
        lineTotal: try item.lineTotal.requiredMoney(),
        participantIDs: assignments[item.id, default: []],
        splitOrigin: item.splitFrom.map {
          ReceiptDraftItem.SplitOrigin(id: $0.itemID, description: $0.description)
        })
    }
    adjustmentSplitMethod = split.adjustmentMethod
    adjustmentOrder =
      split.adjustmentOrder.flatMap(ReceiptTotalAdjustment.validOrder)
      ?? ReceiptTotalAdjustment.order(tipBase: TipSettings.base())
    let hasTip = loadedAdjustments.contains(.tip)
    tipPercentage = hasTip ? split.tipPercentage.flatMap { $0 > 0 ? $0 : nil } : nil
    isTipPercentageUnknown = hasTip && split.tipPercentage == nil
    savingsPercentage =
      loadedAdjustments.contains(.savings)
      ? split.savingsPercentage.flatMap { $0.isFinite ? min(max($0, 0), 100) : nil } : nil
    isCompleted = document.presentation.isCompleted
    unconfirmedAdjustments = document.presentation.unconfirmedAdjustments ?? []
    participants = split.participants.map { participant in
      ReceiptParticipant(
        id: participant.id,
        personID: participant.personID,
        source: ReceiptParticipant.Source(participant.source),
        displayName: participant.displayName,
        lastRequestedAt: participant.lastRequestedAt)
    }
  }
}

nonisolated extension ReceiptParticipant.Source {
  init(_ source: ReceiptDocument.ParticipantSource) {
    switch source.type {
    case .currentUser:
      self = .currentUser(contactIdentifier: source.identifier)
    case .contact:
      self = .contact(identifier: source.identifier ?? "")
    case .manual:
      self = .manual
    }
  }

  var documentSource: ReceiptDocument.ParticipantSource {
    switch self {
    case .currentUser(let identifier):
      ReceiptDocument.ParticipantSource(type: .currentUser, identifier: identifier)
    case .contact(let identifier):
      ReceiptDocument.ParticipantSource(type: .contact, identifier: identifier)
    case .manual:
      ReceiptDocument.ParticipantSource(type: .manual, identifier: nil)
    }
  }
}

nonisolated extension ReceiptDocument {
  @MainActor
  func updating(from draft: ReceiptDraft, at date: Date = Date()) -> ReceiptDocument {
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
    document.receipt = Receipt(
      merchant: Merchant(name: draft.merchantName),
      transaction: Transaction(localDate: draft.date),
      currency: draft.currency,
      items: draft.items.map {
        Item(
          id: $0.id,
          description: $0.description,
          quantity: DecimalString($0.quantity),
          lineTotal: DecimalString($0.lineTotal),
          splitFrom: $0.splitOrigin.map {
            SplitOrigin(itemID: $0.id, description: $0.description)
          })
      },
      amounts: Amounts(
        subtotal: DecimalString(draft.subtotal),
        adjustments: ReceiptTotalAdjustment.allCases.compactMap { kind in
          guard draft.adjustments.contains(kind) else { return nil }
          return Adjustment(
            id: kind.rawValue,
            kind: kind,
            label: kind.title,
            amount: DecimalString(draft.adjustments.signedAmount(of: kind)))
        },
        total: DecimalString(draft.total),
        calculated: draft.calculatedAmounts),
      payment: draft.payment.map {
        Payment(
          method: $0.method,
          lastFour: $0.last4,
          authorizationCode: $0.authCode)
      })
    document.split = Split(
      adjustmentMethod: draft.adjustmentSplitMethod,
      adjustmentOrder: draft.adjustmentOrder,
      tipPercentage: draft.adjustments.contains(.tip) ? draft.tipPercentage ?? 0 : nil,
      savingsPercentage: draft.adjustments.contains(.savings)
        ? draft.savingsPercentageChoice : nil,
      participants: draft.participants.map {
        Participant(
          id: $0.id,
          personID: $0.personID,
          displayName: $0.displayName,
          source: $0.source.documentSource,
          lastRequestedAt: $0.lastRequestedAt)
      },
      itemAssignments: draft.items.map {
        ItemAssignment(
          itemID: $0.id,
          participantIDs: $0.participantIDs.sorted { $0.uuidString < $1.uuidString })
      })
    return document
  }
}

nonisolated extension ReceiptDocument.Amounts {
  /// `amount` when it was entered, or `nil` when it's calculated. A zero amount is calculated,
  /// which is how receipts saved before amounts could be calculated mark one.
  fileprivate func entered(
    _ kind: ReceiptDocument.CalculatedAmount, _ amount: DecimalString
  ) throws -> Money? {
    let money = try amount.requiredMoney()
    return calculated?.contains(kind) == true || money == 0 ? nil : money
  }
}

extension ReceiptDraft {
  /// The amounts saved as calculated, or `nil` when there are none.
  fileprivate var calculatedAmounts: [ReceiptDocument.CalculatedAmount]? {
    let calculated: [ReceiptDocument.CalculatedAmount] =
      (isSubtotalCalculated ? [.subtotal] : []) + (isTotalCalculated ? [.total] : [])
    return calculated.isEmpty ? nil : calculated
  }
}

nonisolated extension ReceiptDraftPersistenceState {
  /// The values the stored split is worked out from.
  var splitInput: ReceiptSplitInput {
    ReceiptSplitInput(
      items: items,
      participants: participants,
      subtotal: subtotal,
      adjustments: adjustments,
      total: total,
      currency: ReceiptCurrency.displayCode(ReceiptCurrency.normalized(currency)),
      adjustmentMethod: adjustmentSplitMethod)
  }
}
