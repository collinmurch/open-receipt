import Foundation
import Testing

// Steps that several stories take on the way to what they're about, named as a person would
// put them.

// MARK: Receipts

extension Story {
  /// Imports a photo of a receipt and reads it, skipping the tip it asks about, which leaves its
  /// items open.
  func importReceipt() {
    tap("New Receipt")
    tap("Import")
    tap("Skip")
  }

  /// Adds Jillian, someone new, to the open receipt.
  func addJillian() {
    addSomeone("Jillian")
  }

  /// Adds someone new, named `name`, to the open receipt.
  func addSomeone(_ name: String) {
    tap("People")
    tap("New Person")
    type(name, into: "Name")
    tap("Add")
    tap("Done")
  }

  /// Says `name` paid the open receipt, from its payments.
  func choosePayer(_ name: String) {
    tap("Paid by")
    tap(name)
    see("Paid by", showing: name)
  }

  /// Splits the imported Comedy Cellar receipt with Jillian, a new person, who had the wings and
  /// the Cucumber 75, leaving the rest to me.
  func splitWithJillian() {
    addJillian()
    tap("Jillian")
    tap("Wings Single")
    tap("Cucumber 75")
    tap("Clear Selection")
    tap("Me")
    for item in [
      "Mid East Combo", "Sangria Red", "Stella Draft", "Bud Lite Draft", "Glass Pinot Grig",
      "Ticket NDP",
    ] {
      tap(item)
    }
  }
}

// MARK: Photos

extension Story {
  /// Sees, in Photos, `count` photos added at `time` or the minute after, as Photos names them:
  /// "Photo, December 15, 18:38". The simulator's own photos are years old.
  func seePhotos(
    _ count: Int = 1, addedAt time: Date, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    let day = Date.FormatStyle().month(.wide).day(.twoDigits)
    let minute = Date.FormatStyle().hour().minute()
    let names = [time, time.addingTimeInterval(60)].map {
      "Photo, \($0.formatted(day)), \($0.formatted(minute))"
    }
    see(count, namedOneOf: names, sourceLocation: sourceLocation)
  }
}
