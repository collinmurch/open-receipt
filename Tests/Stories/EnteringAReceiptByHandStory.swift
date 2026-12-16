import Testing

/// As someone with a receipt the app can't read, I want to enter it myself, so that I can still
/// split it, with its totals worked out for me.
@Suite(.serialized)
final class EnteringAReceiptByHandStory: Story {
  @Test func theTotalsFollowTheItems() {
    startAsNewUser(reading: "comedy-cellar")
    tap("New Receipt")
    tap("Create")
    type("Corner Deli", into: "Merchant")

    addItem("Turkey Club", costing: "1250")
    addItem("Iced Tea", costing: "375")

    see("Subtotal", showing: "$16.25")
    see("Calculated from the items")
    scroll(to: "Calculated from the amounts above")
    see("Total", showing: "$16.25")

    tap("Add Tax")
    type("144", into: "Tax")
    see("Total", showing: "$17.69")
  }

  /// Adds an item from the list's Add Item row, typing its price in cents, as the price field
  /// fills from the right.
  private func addItem(_ name: String, costing cents: String) {
    tap("Add Item")
    type(name, into: "Name")
    type(cents, into: "Line Total")
    goBack()
  }
}
