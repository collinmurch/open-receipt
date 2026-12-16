import CoreGraphics
import SplitKit

/// An item lifted out of a receipt's list to assign it to people, and where its focused copy rises
/// from. The copy shows once both the item's row and the people strip have said where they are.
struct LiftedItem {
  private(set) var id: ReceiptDraftItem.ID?
  /// Whether the item was pressed into focus, and so is already bulging.
  private(set) var startsPressed = false
  var rowFrame: CGRect?
  var stripFrame: CGRect?

  /// Whether an item is lifted, whether or not its copy shows yet.
  var isActive: Bool { id != nil }

  /// Whether the lifted copy is on screen, standing in for its row.
  var isShown: Bool { id != nil && rowFrame != nil && stripFrame != nil }

  mutating func lift(_ id: ReceiptDraftItem.ID, isPressed: Bool) {
    self.id = id
    startsPressed = isPressed
  }

  mutating func drop() {
    id = nil
    rowFrame = nil
  }
}
