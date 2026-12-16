import Testing

/// As someone trying the app, I want a few free reads before I pay, and I want a read that fails
/// to cost me nothing, so that I only pay once I know it works.
@Suite(.serialized)
final class FreeReadsStory: Story {
  @Test func aReadThatFailsGivesItsFreeReadBack() {
    startAsNewUser(reading: "service-unavailable", "comedy-cellar")

    tap("New Receipt")
    tap("Import")
    see("Couldn’t Read Receipt")
    goBack()

    dontSee("Free Reads Left")
  }

  @Test func tryingAFailedReadAgainUsesOneFreeRead() {
    startAsNewUser(reading: "service-unavailable", "comedy-cellar")
    tap("New Receipt")
    tap("Import")
    see("Couldn’t Read Receipt")

    tap("Try Again")
    tap("Skip")
    see("Wings Single")
    goBack()

    see("4 Free Reads Left")
  }
}
