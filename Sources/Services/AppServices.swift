import Foundation
import Observation
import SplitKit

/// Everything the app reaches outside itself through: where receipts and people are kept,
/// Contacts, Private Cloud Compute, the network, and the system activity a read runs under. The
/// app makes one at launch and hands it to the models that work with several of them. Views read
/// it from the environment, which has no default, so a view shown without one stops at once
/// instead of reaching the real ones.
final class AppServices: Observable, Sendable {
  let receipts: ReceiptStorageClient
  let people: PeopleFileStorage
  let contacts: ContactClient
  let parsing: ReceiptParsingClient
  let connectivity: ReceiptConnectivity
  let readActivity: ReceiptReadActivityClient

  init(
    receipts: ReceiptStorageClient,
    people: PeopleFileStorage,
    contacts: ContactClient,
    parsing: ReceiptParsingClient,
    connectivity: ReceiptConnectivity,
    readActivity: ReceiptReadActivityClient
  ) {
    self.receipts = receipts
    self.people = people
    self.contacts = contacts
    self.parsing = parsing
    self.connectivity = connectivity
    self.readActivity = readActivity
  }

  /// The real ones.
  static let live = AppServices(
    receipts: .live, people: .live, contacts: .live, parsing: .live, connectivity: .live,
    readActivity: .live)

  /// The contact new receipts start with as the person using the app.
  func owner() async -> ReceiptOwner? {
    try? await people.owner()
  }
}
