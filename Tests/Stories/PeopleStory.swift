import XCTest

/// As someone who splits bills with the same friends, I want the people I add kept, with how
/// they like to be paid, so that I don't enter them again for every receipt.
final class PeopleStory: StoryTestCase {
  func testSomeoneAddedOnceIsOfferedOnTheNextReceipt() {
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

  func testTheirPaymentMethodLetsMeRequestTheirShare() {
    startAsNewUser(reading: "comedy-cellar")
    importReceipt()
    splitWithJillian()
    tap("Ready for Payments")

    tap("Add Payment Method")
    tap("Select Venmo")
    type("jillian-k", into: "username")
    goBack()

    see("Jillian, Venmo @jillian-k")
    see("Request $50.09")
  }

  func testSomeoneTakenOffAReceiptLeavesTheirItemsToAssign() {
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
