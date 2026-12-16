import Testing

/// As the person who paid, I want tax a receipt doesn't list found from its total, so that the
/// bill still comes to what I paid.
@Suite(.serialized)
final class MissingTaxStory: Story {
  @Test func taxLeftOffTheReceiptIsFoundFromItsTotal() {
    startAsNewUser(reading: "comedy-cellar-without-tax")
    tap("New Receipt")
    tap("Import")

    see("Tax Not Found")
    see("The total is $21.21 more than the items.")
    tap("Add Tax")
    tap("Skip")

    tap("Edit")
    scroll(to: "Total")
    see("Tax", showing: "$21.21")
    see("Total", showing: "$260.21")
  }
}
