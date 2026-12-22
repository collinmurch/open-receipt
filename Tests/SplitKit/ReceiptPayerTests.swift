import Foundation
import ReceiptKit
import Testing

@testable import SplitKit

struct ReceiptPayerTests {
  @Test func ownerPaysByDefault() {
    let draft = ReceiptDraft.fixture()

    #expect(draft.payerID == nil)
    #expect(draft.payer?.id == draft.ownerID)
    #expect(draft.otherPayer == nil)
  }

  @Test func someoneElseCanPay() {
    var draft = ReceiptDraft.fixture()
    let sam = draft.addManualParticipant(named: "Sam")

    draft.setPayer(sam.id)

    #expect(draft.payer?.id == sam.id)
    #expect(draft.otherPayer?.id == sam.id)
  }

  @Test func choosingOwnerIsTheSameAsNeverChoosing() {
    var draft = ReceiptDraft.fixture()
    let sam = draft.addManualParticipant(named: "Sam")
    let untouched = draft

    draft.setPayer(sam.id)
    draft.setPayer(draft.ownerID)

    #expect(draft == untouched)
  }

  @Test func someoneNotOnTheReceiptCantPay() {
    var draft = ReceiptDraft.fixture()

    draft.setPayer(UUID())

    #expect(draft.payerID == nil)
  }

  @Test func removingThePayerMakesTheOwnerPay() {
    var draft = ReceiptDraft.fixture()
    let sam = draft.addManualParticipant(named: "Sam")
    draft.setPayer(sam.id)

    draft.removeParticipant(id: sam.id)

    #expect(draft.payerID == nil)
    #expect(draft.payer?.id == draft.ownerID)
  }

  @Test func removingSomeoneElseKeepsThePayer() {
    var draft = ReceiptDraft.fixture()
    let sam = draft.addManualParticipant(named: "Sam")
    let alex = draft.addManualParticipant(named: "Alex")
    draft.setPayer(sam.id)

    draft.removeParticipant(id: alex.id)

    #expect(draft.payerID == sam.id)
  }

  @Test func changingTheOwnersContactKeepsThePayer() {
    var draft = ReceiptDraft.fixture()
    let sam = draft.addManualParticipant(named: "Sam")
    draft.setPayer(sam.id)

    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    #expect(draft.payerID == sam.id)
  }

  @Test func readingAgainKeepsThePayer() {
    var draft = ReceiptDraft.fixture()
    let sam = draft.addManualParticipant(named: "Sam")
    draft.setPayer(sam.id)

    let reread = ReceiptDraft(receipt: .fixture(items: ["Tea": 3]), replacing: draft)

    #expect(reread.payer?.id == sam.id)
  }

  @Test func whoPaidNeverChangesTheShares() {
    // $1.00 three ways leaves a cent that someone has to take.
    var draft = ReceiptDraft.fixture(items: ["Gum": 1])
    let sam = draft.addManualParticipant(named: "Sam")
    let alex = draft.addManualParticipant(named: "Alex")
    draft.items[0].participantIDs = [draft.ownerID, sam.id, alex.id]
    let before = draft.splitCalculation.amountsOwed

    draft.setPayer(sam.id)

    #expect(draft.splitCalculation.amountsOwed == before)
  }

  // MARK: Storage

  @Test func payerAndPaymentAreStored() throws {
    let date = Date(timeIntervalSince1970: 1_000)
    var draft = ReceiptDraft.fixture()
    let sam = draft.addManualParticipant(named: "Sam")
    draft.setPayer(sam.id)
    draft.recordPayment(to: sam.id, at: date)

    let document = try coded(ReceiptDocument.pending(id: draft.id).updating(from: draft))
    let loaded = try ReceiptDraft(document: document)

    #expect(loaded.payerID == sam.id)
    #expect(loaded.payer?.lastPaidAt == date)
  }

  @Test func payerIsStoredAsPayerId() throws {
    var draft = ReceiptDraft.fixture()
    draft.setPayer(draft.addManualParticipant(named: "Sam").id)

    #expect(try storedSplit(of: draft)["payerId"] != nil)
  }

  @Test func ownerPayingStoresNothing() throws {
    #expect(try storedSplit(of: .fixture())["payerId"] == nil)
  }

  @Test func receiptsSavedBeforePayersArePaidByTheOwner() throws {
    var draft = ReceiptDraft.fixture()
    draft.addManualParticipant(named: "Sam")
    let document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    #expect(document.schemaVersion == 4)

    let loaded = try ReceiptDraft(document: try coded(document))

    #expect(loaded.payer?.id == draft.ownerID)
  }

  @Test func storedPayerNoLongerOnTheReceiptIsTheOwner() throws {
    let draft = ReceiptDraft.fixture()
    var document = ReceiptDocument.pending(id: draft.id).updating(from: draft)
    document.split?.payerID = UUID()

    #expect(try ReceiptDraft(document: document).payerID == nil)
  }

  // MARK: Changing who paid

  @Test func changingThePayerBeforeAnythingIsSentNeedsNoWarning() {
    let (draft, sam, _) = makeGroup()

    #expect(draft.payerChangeWarning(to: sam) == nil)
  }

  @Test func changingThePayerAfterRequestingWarnsWhoWasAsked() {
    var (draft, sam, alex) = makeGroup()
    draft.recordRequest(for: alex)

    #expect(
      draft.payerChangeWarning(to: sam)
        == "You’ve already requested money from Alex. Changing who paid doesn’t cancel that.")
  }

  @Test func changingThePayerAfterPayingThemWarns() {
    var (draft, sam, _) = makeGroup()
    draft.setPayer(sam)
    draft.recordPayment(to: sam)

    #expect(
      draft.payerChangeWarning(to: draft.ownerID)
        == "You’ve already opened a payment to Sam. Changing who paid doesn’t cancel that.")
  }

  @Test func choosingTheSamePayerNeverWarns() {
    var (draft, sam, _) = makeGroup()
    draft.setPayer(sam)
    draft.recordPayment(to: sam)

    #expect(draft.payerChangeWarning(to: sam) == nil)
  }

  /// A receipt the owner is on with Sam and Alex.
  private func makeGroup() -> (
    draft: ReceiptDraft, sam: ReceiptParticipant.ID, alex: ReceiptParticipant.ID
  ) {
    var draft = ReceiptDraft.fixture()
    let sam = draft.addManualParticipant(named: "Sam").id
    let alex = draft.addManualParticipant(named: "Alex").id
    return (draft, sam, alex)
  }

  private func coded(_ document: ReceiptDocument) throws -> ReceiptDocument {
    try JSONDecoder().decode(ReceiptDocument.self, from: JSONEncoder().encode(document))
  }

  private func storedSplit(of draft: ReceiptDraft) throws -> [String: Any] {
    let split = ReceiptDocument.pending(id: draft.id).updating(from: draft).split
    let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(split))
    return try #require(object as? [String: Any])
  }
}
