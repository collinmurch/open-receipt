import Foundation
import Testing

@testable import SplitKit

struct PersonTests {
  @Test func personIsTheirOwnContact() {
    #expect(Person.fixture(name: "Sam", contactIdentifier: "sam").isContact("sam"))
  }

  @Test func personIsNotAnotherContact() {
    #expect(!Person.fixture(name: "Sam", contactIdentifier: "sam").isContact("alex"))
  }

  @Test func personWithoutContactIsNeverAContact() {
    #expect(!Person.fixture(name: "Sam").isContact(nil))
  }

  @Test func resolvesCurrentParticipantByPersonIdentifier() throws {
    let person = Person.fixture(name: "Sam")
    let participant = ReceiptParticipant(
      id: UUID(),
      personID: person.id,
      source: .manual,
      displayName: "Old name")

    #expect([person].person(for: participant) == person)
  }

  @Test func doesNotRelinkDeletedCurrentParticipantByName() {
    let participant = ReceiptParticipant(
      id: UUID(),
      personID: UUID(),
      source: .manual,
      displayName: "Sam")

    #expect([Person.fixture(name: "Sam")].person(for: participant) == nil)
  }

  @Test func resolvesLegacyAppleContactByContactIdentifier() throws {
    let person = Person.fixture(name: "New name", contactIdentifier: "contact-1")
    let participant = ReceiptParticipant(
      id: UUID(),
      source: .contact(identifier: "contact-1"),
      displayName: "Old name")

    #expect([person].person(for: participant) == person)
  }

  @Test func resolvesLegacyCustomPersonByUniqueName() throws {
    let person = Person.fixture(name: "Sam")
    let participant = ReceiptParticipant(
      id: UUID(),
      source: .manual,
      displayName: "sam")

    #expect([person].person(for: participant) == person)
  }

  @Test func doesNotResolveAmbiguousLegacyCustomName() {
    let participant = ReceiptParticipant(
      id: UUID(),
      source: .manual,
      displayName: "Sam")

    #expect(
      [Person.fixture(name: "Sam"), Person.fixture(name: "Sam")].person(for: participant) == nil)
  }

  @Test func relinksDeletedContactParticipantToReaddedContact() {
    let person = Person.fixture(name: "Sam", contactIdentifier: "contact-1")
    let participant = ReceiptParticipant(
      id: UUID(),
      personID: UUID(),
      source: .contact(identifier: "contact-1"),
      displayName: "Sam")

    #expect([person].person(for: participant) == person)
  }

  @Test func prefersLinkedPersonOverSameContact() {
    let linked = Person.fixture(name: "Sam", contactIdentifier: "contact-1")
    let other = Person.fixture(name: "Sam", contactIdentifier: "contact-1")
    let participant = ReceiptParticipant(
      id: UUID(),
      personID: linked.id,
      source: .contact(identifier: "contact-1"),
      displayName: "Sam")

    #expect([other, linked].person(for: participant) == linked)
  }

  @Test func doesNotResolveOwnerByContactIdentifier() {
    let participant = ReceiptParticipant(
      id: UUID(),
      source: .currentUser(contactIdentifier: "me"),
      displayName: "Alex")

    #expect([Person.fixture(name: "Sam", contactIdentifier: "me")].person(for: participant) == nil)
  }
}
