import Testing

/// As someone tidying my library, I want deleted receipts kept for a while, so that I can bring
/// one back when I delete it by mistake.
@Suite(.serialized)
final class DeletingReceiptsStory: Story {
  @Test func aDeletedReceiptCanBeRestored() {
    startAsNewUser(reading: "comedy-cellar")
    importReceipt()
    goBack()

    hold("Comedy Cellar")
    tap("Delete")
    dontSee("Comedy Cellar, Sep 26")

    tap("Recently Deleted")
    hold("Comedy Cellar")
    tap("Restore")
    goBack()

    see("Comedy Cellar, Sep 26, $260.21")
  }
}
