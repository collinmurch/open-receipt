import Testing

/// As someone checking a read receipt, I want to know when its items don't come to its subtotal,
/// so that I can add what was missed before splitting it.
@Suite(.serialized)
final class ItemsThatDontAddUpStory: Story {
  @Test func aMissedItemCanBeAdded() {
    startAsNewUser(reading: "comedy-cellar-missing-an-item")
    importReceipt()

    scroll(to: "Items are $16.00 short")
    tap("Add Item")
    type("Cucumber 75", into: "Name")
    goBack()
    see("Cucumber 75, Quantity 1, $16.00")
    tap("Done")

    scrollToEnd()
    dontSee("Items are $16.00 short")
  }
}
