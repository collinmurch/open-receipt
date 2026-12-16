import XCTest

/// As the person who paid, I want to give each item to whoever had it, so that everyone pays for
/// what they had, with their part of the tax.
final class SplittingTheBillStory: StoryTestCase {
  func testEachPersonPaysForWhatTheyHad() {
    startAsNewUser(reading: "comedy-cellar")
    importReceipt()

    splitWithJillian()

    see("Jillian", showing: "$50.09")
    see("Me", showing: "$210.12")
  }
}
