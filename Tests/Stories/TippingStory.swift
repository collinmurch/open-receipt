import Testing

/// As the person who paid, I want the tip split along with the bill, so that everyone pays their
/// part of it, whether I choose it now or wrote it on the receipt.
@Suite(.serialized)
final class TippingStory: Story {
  @Test func aChosenTipIsAddedToTheTotal() {
    startAsNewUser(reading: "comedy-cellar")
    tap("New Receipt")
    tap("Import")

    see("Did You Tip?")
    tap("18%")
    see("$43.02 is 18% of $239.00 before tax.")
    tap("Add Tip")
    goBack()

    see("Comedy Cellar, Sep 26, $303.23")
  }

  @Test func aTipWrittenInAfterPrintingIsFilledIn() {
    startAsNewUser(reading: "comedy-cellar-tipped")
    tap("New Receipt")
    tap("Import")

    see("The total is $40.00 more than the subtotal and tax, so that’s filled in as the tip.")
    see("Tip", showing: "$40.00")
    tap("Add Tip")
    goBack()

    see("Comedy Cellar, Sep 26, $300.21")
  }
}
