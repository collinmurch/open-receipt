import Foundation
import Testing

@testable import SplitKit
@testable import open_receipt

final class PeopleFileStorageTests {
  /// A folder only this test uses, removed when it ends.
  private let rootURL = URL.temporaryDirectory.appending(
    path: UUID().uuidString, directoryHint: .isDirectory)
  private let storage: PeopleFileStorage

  init() {
    storage = PeopleFileStorage(rootURL: rootURL)
  }

  deinit {
    try? FileManager.default.removeItem(at: rootURL)
  }

  @Test func includedPeopleAreSortedByMostRecentUse() async throws {
    _ = try await storage.include(
      id: nil,
      displayName: "Older",
      contactIdentifier: nil,
      at: Date(timeIntervalSince1970: 1))
    _ = try await storage.include(
      id: nil,
      displayName: "Newer",
      contactIdentifier: nil,
      at: Date(timeIntervalSince1970: 2))

    let people = try await storage.list()

    #expect(people.map(\.displayName) == ["Newer", "Older"])
  }

  @Test func includingSavedPersonUpdatesLastIncludedDate() async throws {
    let person = try await storage.include(
      id: nil,
      displayName: "Sam",
      contactIdentifier: nil,
      at: Date(timeIntervalSince1970: 1))

    let updated = try await storage.include(
      id: person.id,
      displayName: person.displayName,
      contactIdentifier: nil,
      at: Date(timeIntervalSince1970: 2))

    #expect(updated.id == person.id)
    #expect(updated.lastIncludedAt == Date(timeIntervalSince1970: 2))
  }

  @Test func contactIdentifierDeduplicatesPeople() async throws {
    let first = try await storage.include(
      id: nil,
      displayName: "Sam",
      contactIdentifier: "contact-1",
      at: Date(timeIntervalSince1970: 1))

    let second = try await storage.include(
      id: nil,
      displayName: "Sam Lee",
      contactIdentifier: "contact-1",
      at: Date(timeIntervalSince1970: 2))
    let people = try await storage.list()

    #expect(second.id == first.id)
    #expect(people.count == 1)
    #expect(second.displayName == "Sam Lee")
  }

  @Test func manualPeopleWithEqualNamesRemainDistinct() async throws {
    _ = try await storage.include(
      id: nil,
      displayName: "Sam",
      contactIdentifier: nil,
      at: Date(timeIntervalSince1970: 1))
    _ = try await storage.include(
      id: nil,
      displayName: "Sam",
      contactIdentifier: nil,
      at: Date(timeIntervalSince1970: 2))
    let people = try await storage.list()

    #expect(people.count == 2)
  }

  @Test func saveNormalizesVenmoUsername() async throws {
    var person = try await storage.include(
      id: nil,
      displayName: "Sam",
      contactIdentifier: nil,
      at: Date(timeIntervalSince1970: 1))
    person.paymentMethods.venmo = .init(username: " @sam ")

    let saved = try await storage.save(person)

    #expect(saved.paymentMethods.venmo?.recipient.value == "sam")
    #expect(saved.paymentMethods.venmo?.customUsername == "sam")
  }

  @Test func saveNormalizesVenmoRecipientAndPreservesCustomUsername() async throws {
    var person = try await storage.include(
      id: nil,
      displayName: "Sam",
      contactIdentifier: "contact-1",
      at: Date(timeIntervalSince1970: 1))
    person.paymentMethods.venmo = .init(
      recipient: .init(kind: .phoneNumber, value: "  646.863.9557  "),
      customUsername: " @sam ")

    let saved = try await storage.save(person)

    #expect(saved.paymentMethods.venmo?.recipient.value == "646.863.9557")
    #expect(saved.paymentMethods.venmo?.customUsername == "sam")
  }

  @Test func saveNormalizesCashAppCashtag() async throws {
    var person = try await storage.include(
      id: nil,
      displayName: "Sam",
      contactIdentifier: nil,
      at: Date(timeIntervalSince1970: 1))
    person.paymentMethods.cashApp = .init(cashtag: " $$sam-123 ")

    let saved = try await storage.save(person)

    #expect(saved.paymentMethods.cashApp?.cashtag == "sam-123")
    #expect(saved.paymentMethods.cashApp?.displayValue == "$sam-123")
  }

  @Test func saveNormalizesIMessageRecipient() async throws {
    var person = try await storage.include(
      id: nil,
      displayName: "Sam",
      contactIdentifier: nil,
      at: Date(timeIntervalSince1970: 1))
    person.paymentMethods.iMessage = .init(
      recipient: .init(kind: .custom, value: " sam@example.com "))

    let saved = try await storage.save(person)

    #expect(saved.paymentMethods.iMessage?.recipient.value == "sam@example.com")
  }

  @Test func savePersistsContactDefaultPaymentMethod() async throws {
    var person = try await storage.include(
      id: nil,
      displayName: "Sam",
      contactIdentifier: nil,
      at: Date(timeIntervalSince1970: 1))
    person.paymentMethods.defaultMethod = PaymentMethod.none

    _ = try await storage.save(person)
    let people = try await storage.list()
    let saved = try #require(people.first)

    #expect(saved.paymentMethods.defaultMethod == PaymentMethod.none)
  }

  @Test func deleteRemovesSavedPerson() async throws {
    let person = try await storage.include(
      id: nil,
      displayName: "Sam",
      contactIdentifier: nil,
      at: Date(timeIntervalSince1970: 1))

    try await storage.delete(id: person.id)
    let people = try await storage.list()

    #expect(people.isEmpty)
  }

  @Test func ownerIsUnsetByDefault() async throws {
    let owner = try await storage.owner()

    #expect(owner == nil)
  }

  @Test func setOwnerPersists() async throws {
    let owner = ReceiptOwner(contactIdentifier: "me", displayName: "Alex")

    try await storage.setOwner(owner)

    let reloaded = PeopleFileStorage(rootURL: rootURL)
    let stored = try await reloaded.owner()
    #expect(stored == owner)
  }

  @Test func setOwnerReplacesExistingOwner() async throws {
    try await storage.setOwner(ReceiptOwner(contactIdentifier: "a", displayName: "Alex"))
    let replacement = ReceiptOwner(contactIdentifier: "b", displayName: "Blair")

    try await storage.setOwner(replacement)

    let stored = try await storage.owner()
    #expect(stored == replacement)
  }

  @Test func setOwnerToNilClearsOwner() async throws {
    try await storage.setOwner(ReceiptOwner(contactIdentifier: "a", displayName: "Alex"))

    try await storage.setOwner(nil)

    let stored = try await storage.owner()
    #expect(stored == nil)
  }

  @Test func adoptOwnerStoresOwnerWhenUnset() async throws {
    let owner = ReceiptOwner(contactIdentifier: "a", displayName: "Alex")

    let adopted = try await storage.adoptOwner(owner)

    let stored = try await storage.owner()
    #expect(adopted == owner)
    #expect(stored == owner)
  }

  @Test func adoptOwnerKeepsExistingOwner() async throws {
    let existing = ReceiptOwner(contactIdentifier: "a", displayName: "Alex")
    try await storage.setOwner(existing)

    let adopted = try await storage.adoptOwner(
      ReceiptOwner(contactIdentifier: "b", displayName: "Blair"))

    let stored = try await storage.owner()
    #expect(adopted == existing)
    #expect(stored == existing)
  }

  @Test func ownerDoesNotAffectPeopleList() async throws {
    try await storage.setOwner(ReceiptOwner(contactIdentifier: "a", displayName: "Alex"))

    let people = try await storage.list()

    #expect(people.isEmpty)
  }
}
