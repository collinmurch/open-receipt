import Foundation
import Testing

/// As the person who paid, I want to save the split's breakdown to my photos, so that I can send
/// it however I like, or keep it.
@Suite(.serialized)
final class SavingBreakdownsStory: Story {
  @Test func tappingAShareOpensItsBreakdownAndTheirNameTheirContact() {
    startAsNewUser(reading: "comedy-cellar")
    importReceipt()
    splitWithJillian()
    tap("Ready for Payments")

    tap("$50.09")
    see("Comedy Cellar – Jillian")
    tap("Close")
    tap("Jillian")
    see("Remove From Receipt")
  }

  @Test func eachPageSavedIsAddedToPhotos() {
    startAsNewUser(reading: "comedy-cellar")
    importReceipt()
    splitWithJillian()
    tap("Ready for Payments")
    tap("Share Group Breakdown")

    let saved = Date.now
    tap("Share")
    tap("Save Image")
    allow("add photos")
    tap("All Pages")
    tap("Share")
    tap("Save 3 Images")

    openPhotos()
    seePhotos(4, addedAt: saved)
  }
}
