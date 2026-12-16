import Testing

/// As someone who has used every free read, I want to unlock reading with one purchase, so that
/// the receipt in front of me is read without starting over.
@Suite(.serialized)
final class UnlimitedReadingStory: Story {
  @Test func unlockingReadsTheReceiptThatAskedForIt() {
    startHavingUsedEveryFreeRead(reading: "comedy-cellar")
    see("Free Reads Used")

    tap("New Receipt")
    tap("Import")
    tap("Unlock Unlimited Reading")
    tap("Unlock for $2.99")
    tap("Skip")

    see("Wings Single, Quantity 2, $30.00")
    goBack()
    dontSee("Free Reads Used")
  }
}
