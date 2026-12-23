import Testing

/// As someone who splits bills with the same friends, I want the people I add kept, with how
/// they like to be paid, so that I don't enter them again for every receipt.
@Suite(.serialized)
final class PeopleStory: Story {
  @Test func someoneAddedOnceIsOfferedOnTheNextReceipt() {
    startAsNewUser(reading: "comedy-cellar")
    importReceipt()
    addJillian()
    goBack()

    importReceipt()
    tap("People")
    tap("Jillian")
    tap("Done")

    see("Jillian", showing: "$0.00")
  }

  @Test func theirPaymentMethodLetsMeRequestTheirShare() {
    startAsNewUser(reading: "comedy-cellar")
    importReceipt()
    splitWithJillian()
    tap("Ready for Payments")

    tap("Add Payment Method")
    tap("Select Venmo")
    type("jillian-k", into: "username")
    tap("Close")

    see("Jillian, Venmo @jillian-k")
    see("Request $50.09")
  }

  @Test func someoneTakenOffAReceiptLeavesTheirItemsToAssign() {
    startAsNewUser(reading: "comedy-cellar")
    importReceipt()
    splitWithJillian()
    tap("Ready for Payments")

    tap("Jillian")
    tap("Remove From Receipt")
    tap("Remove")

    dontSee("Jillian")
    see("Assign all items before sending requests.")
  }
}
