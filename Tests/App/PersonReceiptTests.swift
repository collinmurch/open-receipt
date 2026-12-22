import Foundation
import ReceiptKit
import Testing

@testable import SplitKit
@testable import open_receipt

struct PersonReceiptTests {
  @Test func owedIsPersonsShare() throws {
    let sam = Person.fixture(name: "Sam")
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    let participant = draft.addPerson(sam)
    draft.items[0].participantIDs = [participant.id]
    draft.items[1].participantIDs = [draft.ownerID]

    let receipt = try #require(make(draft, person: sam, people: [sam]))

    #expect(receipt.standing == .owesYou(6.6))
    #expect(receipt.currency == "USD")
  }

  @Test func owedIsNilWhileItemsAreUnassigned() throws {
    let sam = Person.fixture(name: "Sam")
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    let participant = draft.addPerson(sam)
    draft.items[0].participantIDs = [participant.id]

    let receipt = try #require(make(draft, person: sam, people: [sam]))

    #expect(receipt.standing == nil)
  }

  @Test func youOweThePersonWhoPaidYourShare() throws {
    let (draft, sam, _) = makeSplit(paidBySam: true)

    #expect(try #require(make(draft, person: sam, people: [sam])).standing == .youOwe(4))
  }

  @Test func othersOweThePersonWhoPaid() throws {
    let (draft, sam, alex) = makeSplit(paidBySam: true)

    let receipt = try #require(make(draft, person: alex, people: [sam, alex]))

    #expect(receipt.standing == .owesPayer(9, payer: "Sam"))
  }

  @Test func othersOweYouWhenYouPaid() throws {
    let (draft, sam, alex) = makeSplit(paidBySam: false)

    #expect(
      try #require(make(draft, person: alex, people: [sam, alex])).standing == .owesYou(9))
  }

  @Test func youOweSomeoneWhoseShareIsNegative() throws {
    let sam = Person.fixture(name: "Sam")
    var draft = ReceiptDraft.fixture(items: ["Coffee": 10, "Refund": -4])
    let participant = draft.addPerson(sam)
    draft.items[0].participantIDs = [draft.ownerID]
    draft.items[1].participantIDs = [participant.id]

    #expect(try #require(make(draft, person: sam, people: [sam])).standing == .youOwe(4))
  }

  @Test func youOweNothingWhenYouHadNothingAndTheyPaid() throws {
    let sam = Person.fixture(name: "Sam")
    var draft = ReceiptDraft.fixture(items: ["Coffee": 10])
    let participant = draft.addPerson(sam)
    draft.items[0].participantIDs = [participant.id]
    draft.setPayer(participant.id)

    #expect(try #require(make(draft, person: sam, people: [sam])).standing == .owesYou(0))
  }

  @Test func personNotOnReceiptIsLeftOut() {
    let sam = Person.fixture(name: "Sam")
    let alex = Person.fixture(name: "Alex")
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    draft.addPerson(alex)

    #expect(make(draft, person: sam, people: [sam, alex]) == nil)
  }

  @Test func legacyParticipantMatchesByName() {
    let sam = Person.fixture(name: "Sam")
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    draft.addManualParticipant(named: "Sam")
    var document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    document.split?.participants[1].personID = nil

    #expect(
      PersonReceipt.make(
        summary: .fixture(id: draft.id),
        document: document,
        person: sam,
        people: [sam]) != nil)
  }

  @Test func deletedContactMatchesReaddedPerson() throws {
    let deleted = Person.fixture(name: "Sam", contactIdentifier: "contact-1")
    let readded = Person.fixture(name: "Sam", contactIdentifier: "contact-1")
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    let participant = draft.addPerson(deleted)
    draft.items[0].participantIDs = [participant.id]
    draft.items[1].participantIDs = [draft.ownerID]

    let receipt = try #require(make(draft, person: readded, people: [readded]))

    #expect(receipt.standing == .owesYou(6.6))
  }

  @Test func owedAddsLegacyAndLinkedParticipantsForSamePerson() throws {
    let sam = Person.fixture(name: "Sam")
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    let legacy = draft.addManualParticipant(named: "Sam")
    let linked = draft.addPerson(sam)
    draft.items[0].participantIDs = [legacy.id]
    draft.items[1].participantIDs = [linked.id]
    var document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    document.split?.participants[1].personID = nil

    let receipt = try #require(
      PersonReceipt.make(
        summary: .fixture(id: draft.id),
        document: document,
        person: sam,
        people: [sam]))

    #expect(receipt.standing == .owesYou(11))
  }

  @Test func currentUserIsNotMatched() {
    let owner = Person.fixture(name: "Alex", contactIdentifier: "me")
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    #expect(make(draft, person: owner, people: [owner]) == nil)
  }

  @Test func loadSkipsUnreadAndUnavailableReceipts() async {
    let sam = Person.fixture(name: "Sam")
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    draft.addPerson(sam)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    let summaries = [
      ReceiptSummary.fixture(status: .pending, personIDs: [sam.id]),
      ReceiptSummary.fixture(isUnavailable: true, personIDs: [sam.id]),
      ReceiptSummary.fixture(id: draft.id, personIDs: [sam.id]),
    ]

    let receipts = await PersonReceipt.load(
      for: sam,
      in: summaries,
      people: [sam],
      storage: makeStorage { _ in document })

    #expect(receipts.map(\.id) == [draft.id])
  }

  @Test func loadSkipsReceiptsThatFailToLoad() async {
    let sam = Person.fixture(name: "Sam")

    let receipts = await PersonReceipt.load(
      for: sam,
      in: [ReceiptSummary.fixture(personIDs: [sam.id])],
      people: [sam],
      storage: makeStorage { _ in throw TestError.failed })

    #expect(receipts.isEmpty)
  }

  @Test func loadSkipsReceiptsWithoutThePersonUnloaded() async {
    let sam = Person.fixture(name: "Sam")
    let loads = CallCounter()

    let receipts = await PersonReceipt.load(
      for: sam,
      in: [ReceiptSummary.fixture(personIDs: [UUID()])],
      people: [sam],
      storage: makeStorage { _ in
        loads.increment()
        throw TestError.failed
      })

    let count = loads.value
    #expect(receipts.isEmpty)
    #expect(count == 0)
  }

  @Test func summaryMayIncludeSavedPersonOnReceipt() throws {
    let sam = Person.fixture(name: "Sam")
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    draft.addPerson(sam)
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    #expect(try ReceiptSummary(document).mayInclude(sam))
  }

  @Test func summaryExcludesSavedPersonNotOnReceipt() throws {
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    draft.addPerson(.fixture(name: "Alex"))
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    #expect(try !ReceiptSummary(document).mayInclude(.fixture(name: "Sam")))
  }

  @Test func summaryMayIncludeReaddedPersonForSameContact() throws {
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    draft.addPerson(.fixture(name: "Sam", contactIdentifier: "contact-1"))
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    #expect(
      try ReceiptSummary(document).mayInclude(
        .fixture(name: "Sam", contactIdentifier: "contact-1")))
  }

  @Test func summaryExcludesOwnerContact() throws {
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)

    #expect(
      try !ReceiptSummary(document).mayInclude(.fixture(name: "Alex", contactIdentifier: "me")))
  }

  @Test func summaryMayIncludeAnyoneWithUnlinkedParticipant() throws {
    var draft = ReceiptDraft.fixture(items: ["Sandwich": 6, "Coffee": 4], tax: 1)
    draft.addManualParticipant(named: "Sam")
    var document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    document.split?.participants[1].personID = nil

    #expect(try ReceiptSummary(document).mayInclude(.fixture(name: "Sam")))
  }

  /// A receipt where the owner had $4, Sam $6, and Alex $9.
  private func makeSplit(paidBySam: Bool) -> (draft: ReceiptDraft, sam: Person, alex: Person) {
    let sam = Person.fixture(name: "Sam")
    let alex = Person.fixture(name: "Alex")
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4, "Sandwich": 6, "Lunch": 9])
    draft.items[0].participantIDs = [draft.ownerID]
    draft.items[1].participantIDs = [draft.addPerson(sam).id]
    draft.items[2].participantIDs = [draft.addPerson(alex).id]
    if paidBySam { draft.setPayer(draft.participant(forPersonID: sam.id)?.id) }
    return (draft, sam, alex)
  }

  private func make(_ draft: ReceiptDraft, person: Person, people: [Person]) -> PersonReceipt? {
    PersonReceipt.make(
      summary: .fixture(id: draft.id),
      document: ReceiptDocument.pending(id: draft.id).updating(from: draft),
      person: person,
      people: people)
  }

  private func makeStorage(
    load: @escaping @Sendable (UUID) async throws -> ReceiptDocument
  ) -> ReceiptStorageClient {
    var storage = ReceiptStorageClient.unimplemented
    storage.list = { [] }
    storage.load = load
    return storage
  }
}
