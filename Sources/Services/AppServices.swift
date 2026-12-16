import Foundation
import Observation
import SplitKit

/// Everything the app reaches outside itself through: where receipts and people are kept,
/// Contacts, and Private Cloud Compute. The app makes one at launch and hands it to the models
/// that work with several of them. Views read it from the environment, which has no default, so a
/// view shown without one stops at once instead of reaching the real ones.
final class AppServices: Observable, Sendable {
  let receipts: ReceiptStorageClient
  let people: PeopleFileStorage
  let contacts: ContactClient
  let parsing: ReceiptParsingClient

  init(
    receipts: ReceiptStorageClient,
    people: PeopleFileStorage,
    contacts: ContactClient,
    parsing: ReceiptParsingClient
  ) {
    self.receipts = receipts
    self.people = people
    self.contacts = contacts
    self.parsing = parsing
  }

  /// The real ones.
  static let live = AppServices(
    receipts: .live, people: .live, contacts: .live, parsing: .standard)

  /// The contact new receipts start with as the person using the app.
  func owner() async -> ReceiptOwner? {
    try? await people.owner()
  }
}
