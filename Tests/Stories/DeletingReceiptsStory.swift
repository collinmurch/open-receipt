import XCTest

/// As someone tidying my library, I want deleted receipts kept for a while, so that I can bring
/// one back when I delete it by mistake.
final class DeletingReceiptsStory: StoryTestCase {
  func testADeletedReceiptCanBeRestored() {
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
