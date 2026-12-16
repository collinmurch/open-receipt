import Foundation

/// Assigning a receipt's items to the people selected in its strip.
///
/// With no one selected, tapping an item someone shares selects its people, and tapping it again
/// lets them go. With people selected, tapping any other item, or sweeping two fingers across
/// items, assigns them to the people or takes them off, by whether the first item had them all.
public nonisolated struct ReceiptAssignment: Sendable {
  /// The people selected in the strip.
  public private(set) var participantIDs: Set<ReceiptParticipant.ID> = []
  /// The item whose people were copied into the selection, until anything else changes it.
  private var seededItemID: ReceiptDraftItem.ID?
  private var sweep: ReceiptItemSweep?

  public init() {}

  public var hasSelection: Bool { !participantIDs.isEmpty }

  /// Whether `item` is shared by everyone selected.
  public func isAssigned(_ item: ReceiptDraftItem) -> Bool {
    hasSelection && participantIDs.isSubset(of: item.participantIDs)
  }

  /// Selects `participantID`, or lets them go if they're selected.
  public mutating func toggle(_ participantID: ReceiptParticipant.ID) {
    seededItemID = nil
    if participantIDs.remove(participantID) == nil {
      participantIDs.insert(participantID)
    }
  }

  public mutating func clear() {
    seededItemID = nil
    participantIDs = []
  }

  /// Lets go of anyone selected who is no longer on the receipt.
  public mutating func keep(_ participants: [ReceiptParticipant]) {
    seededItemID = nil
    participantIDs.formIntersection(participants.map(\.id))
  }

  /// Taps `itemID` while splitting `draft`, returning `false` when the tap does nothing here: with
  /// no one selected, an item no one shares lifts into focus instead.
  public mutating func tap(_ itemID: ReceiptDraftItem.ID, in draft: inout ReceiptDraft) -> Bool {
    guard let item = draft.items.first(where: { $0.id == itemID }) else { return false }
    if !hasSelection {
      guard !item.participantIDs.isEmpty else { return false }
      participantIDs = item.participantIDs
      seededItemID = itemID
    } else if seededItemID == itemID {
      clear()
    } else {
      draft.toggleAssignment(of: participantIDs, to: itemID)
      seededItemID = nil
    }
    return true
  }

  /// Extends a two-finger sweep to `itemID`, starting it there if it's the first item the fingers
  /// reach. Returns whether that changed which items the sweep covers.
  public mutating func sweep(to itemID: ReceiptDraftItem.ID, in draft: inout ReceiptDraft) -> Bool {
    if sweep == nil {
      sweep = ReceiptItemSweep(startingAt: itemID, in: draft.items, participantIDs: participantIDs)
      guard sweep != nil else { return false }
    } else if sweep?.extend(to: itemID) != true {
      return false
    }
    seededItemID = nil
    if let sweep { draft.apply(sweep) }
    return true
  }

  /// Ends a two-finger sweep, leaving the items as it last left them.
  public mutating func endSweep() {
    sweep = nil
  }
}
