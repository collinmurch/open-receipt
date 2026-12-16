import Testing

/// As someone holding a receipt, I want the app to read it for me, so that I never type its
/// items in myself.
@Suite(.serialized)
final class ReadingReceiptsStory: Story {
  @Test func anImportedReceiptIsReadIntoItsItemsAndKept() {
    startAsNewUser(reading: "comedy-cellar")

    tap("New Receipt")
    tap("Import")
    see("Did You Tip?")
    tap("Skip")

    see("Wings Single, Quantity 2, $30.00")
    see("Ticket NDP, Quantity 4, $100.00")

    goBack()
    see("Comedy Cellar, Sep 26, $260.21")

    relaunch()
    see("Comedy Cellar, Sep 26, $260.21")
  }
}
