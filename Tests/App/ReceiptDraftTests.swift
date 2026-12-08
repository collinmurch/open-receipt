import ReceiptKit
import XCTest

@testable import open_receipt

@MainActor
final class ReceiptDraftTests: XCTestCase {
  func testNewDraftStartsWithCurrentUser() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    XCTAssertEqual(draft.participants.count, 1)
    XCTAssertEqual(draft.participants.first?.source, .currentUser(contactIdentifier: nil))
    XCTAssertEqual(draft.participants.first?.displayName, "Me")
  }

  func testNewDraftStartsWithOwner() {
    let draft = ReceiptDraft(
      receipt: ParsedReceipt(),
      owner: ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    XCTAssertEqual(draft.currentUser?.source, .currentUser(contactIdentifier: "me"))
    XCTAssertEqual(draft.currentUser?.displayName, "Alex")
  }

  func testNewDraftUsesRequestedAdjustmentSplitMethod() {
    let draft = ReceiptDraft(receipt: ParsedReceipt(), adjustmentSplitMethod: .even)

    XCTAssertEqual(draft.adjustmentSplitMethod, .even)
  }

  func testSetOwnerUpdatesCurrentUser() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let currentUserID = draft.currentUser?.id

    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    XCTAssertEqual(draft.currentUser?.id, currentUserID)
    XCTAssertEqual(draft.currentUser?.source, .currentUser(contactIdentifier: "me"))
    XCTAssertEqual(draft.currentUser?.displayName, "Alex")
  }

  func testSetOwnerKeepsCurrentUserAssignments() throws {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let currentUserID = try XCTUnwrap(draft.currentUser?.id)
    draft.items[0].participantIDs = [currentUserID]

    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    XCTAssertEqual(draft.items[0].participantIDs, [currentUserID])
  }

  func testSetOwnerMarksDurableChange() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let revision = draft.persistenceRevision

    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    XCTAssertNotEqual(draft.persistenceRevision, revision)
  }

  func testClearingOwnerRestoresDefaultName() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    draft.setOwner(nil)

    XCTAssertEqual(draft.currentUser?.source, .currentUser(contactIdentifier: nil))
    XCTAssertEqual(draft.currentUser?.displayName, "Me")
  }

  func testOwnerIsNotMatchedAsContactParticipant() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    XCTAssertNil(draft.participant(forContactIdentifier: "me"))
  }

  func testNewDraftConvertsReceiptItems() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    XCTAssertEqual(draft.items.count, 1)
    XCTAssertEqual(draft.items.first?.description, "Coffee")
    XCTAssertEqual(draft.items.first?.lineTotal, 4.50)
    XCTAssertEqual(draft.items.first?.participantIDs, [])
  }

  func testNewDraftTreatsZeroAdjustmentsAsMissing() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    XCTAssertTrue(draft.adjustments.isEmpty)
  }

  func testNewDraftKeepsSelectedBackgroundStyle() {
    let draft = ReceiptDraft(
      receipt: ParsedReceipt(total: 4.50),
      backgroundStyle: .peach)

    XCTAssertEqual(draft.backgroundStyle, .peach)
  }

  func testNewDraftIncludesNonzeroTax() {
    let receipt = ParsedReceipt(subtotal: 4.50, tax: 0.50, total: 5)

    let draft = ReceiptDraft(receipt: receipt)

    XCTAssertTrue(draft.adjustments.contains(.tax))
  }

  func testPersonIsDeduplicatedByIdentifier() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let person = Person.fixture(name: "Sam Lee", contactIdentifier: "contact-1")

    draft.addPerson(person)
    draft.addPerson(person)

    XCTAssertEqual(draft.participants.count, 2)
  }

  func testPersonSnapshotUpdatesWhenAddedAgain() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    var person = Person.fixture(name: "Sam Lee", contactIdentifier: "contact-1")
    draft.addPerson(person)

    person.displayName = "Samantha Lee"
    draft.addPerson(person)

    XCTAssertEqual(
      draft.participant(forContactIdentifier: "contact-1")?.displayName, "Samantha Lee")
  }

  func testCurrentUserCannotBeRemoved() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.removeParticipant(id: draft.ownerID)

    XCTAssertEqual(draft.participants.count, 1)
  }

  func testRemovingParticipantClearsItemAssignments() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    draft.items[0].participantIDs.insert(participant.id)

    draft.removeParticipant(id: participant.id)

    XCTAssertTrue(draft.items[0].participantIDs.isEmpty)
  }

  func testToggleAssignmentAddsMultipleParticipants() throws {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    let itemID = try XCTUnwrap(draft.items.first?.id)

    draft.toggleAssignment(of: [draft.ownerID, participant.id], to: itemID)

    XCTAssertEqual(draft.items[0].participantIDs, [draft.ownerID, participant.id])
  }

  func testToggleAssignmentRemovesSelectedParticipantsWhenAllAreAssigned() throws {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let itemID = try XCTUnwrap(draft.items.first?.id)
    draft.items[0].participantIDs = [draft.ownerID]

    draft.toggleAssignment(of: [draft.ownerID], to: itemID)

    XCTAssertTrue(draft.items[0].participantIDs.isEmpty)
  }

  func testToggleAssignmentCompletesPartialSelection() throws {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    let itemID = try XCTUnwrap(draft.items.first?.id)
    draft.items[0].participantIDs = [draft.ownerID]

    draft.toggleAssignment(of: [draft.ownerID, participant.id], to: itemID)

    XCTAssertEqual(draft.items[0].participantIDs, [draft.ownerID, participant.id])
  }

  func testToggleAssignmentIgnoresRemovedParticipant() throws {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    let itemID = try XCTUnwrap(draft.items.first?.id)
    draft.removeParticipant(id: participant.id)

    draft.toggleAssignment(of: [participant.id], to: itemID)

    XCTAssertTrue(draft.items[0].participantIDs.isEmpty)
  }

  func testClearAssignmentsRemovesEveryoneFromItem() throws {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    let itemID = try XCTUnwrap(draft.items.first?.id)
    draft.items[0].participantIDs = [draft.ownerID, participant.id]

    draft.clearAssignments(of: itemID)

    XCTAssertTrue(draft.items[0].participantIDs.isEmpty)
  }

  func testClearAssignmentsLeavesOtherItemsAssigned() {
    let draft = ReceiptDraft(
      receipt: ParsedReceipt(
        merchantName: "Cafe",
        subtotal: 8.00,
        total: 8.00,
        items: [
          ReceiptItem(description: "Coffee", quantity: 1, lineTotal: 4.50),
          ReceiptItem(description: "Muffin", quantity: 1, lineTotal: 3.50),
        ]))
    let itemID = draft.items[0].id
    draft.items[0].participantIDs = [draft.ownerID]
    draft.items[1].participantIDs = [draft.ownerID]

    draft.clearAssignments(of: itemID)

    XCTAssertEqual(draft.items[1].participantIDs, [draft.ownerID])
  }

  func testNewDraftIsNotCompleted() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    XCTAssertFalse(draft.isCompleted)
  }

  func testCompletingDraftAdvancesPersistenceRevisionOnce() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let revision = draft.persistenceRevision

    draft.complete()
    draft.complete()

    XCTAssertTrue(draft.isCompleted)
    XCTAssertEqual(draft.persistenceRevision, revision + 1)
  }

  func testRecordingRequestStoresDateForParticipant() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    let date = Date(timeIntervalSince1970: 1_700_000_000)

    draft.recordRequest(for: participant.id, at: date)

    XCTAssertEqual(
      draft.participants.first { $0.id == participant.id }?.lastRequestedAt,
      date)
  }

  func testRecordingRequestAdvancesPersistenceRevision() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    let revision = draft.persistenceRevision

    draft.recordRequest(for: participant.id)

    XCTAssertEqual(draft.persistenceRevision, revision + 1)
  }

  func testRecordingRequestIgnoresUnknownParticipant() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let revision = draft.persistenceRevision

    draft.recordRequest(for: UUID())

    XCTAssertEqual(draft.persistenceRevision, revision)
  }

  func testIssuesUpdateAfterCurrencyIsFixed() {
    let receipt = ParsedReceipt(
      merchantName: "Cafe",
      subtotal: 4.50,
      total: 4.50,
      currency: "US")
    let draft = ReceiptDraft(receipt: receipt)

    draft.currency = "USD"

    XCTAssertFalse(draft.issues.contains(.invalidCurrency))
  }

  func testIssuesRefreshAfterEditFollowingRead() {
    let draft = ReceiptDraft(receipt: ParsedReceipt(merchantName: "Cafe", total: 4.50))
    XCTAssertFalse(draft.issues.contains(.invalidCurrency))

    draft.currency = "US"

    XCTAssertTrue(draft.issues.contains(.invalidCurrency))
  }

  func testTotalsThatDontAddUpAreNotAnIssue() {
    let receipt = ParsedReceipt(
      merchantName: "Cafe",
      subtotal: 10,
      tax: 1,
      total: 20)
    let draft = ReceiptDraft(receipt: receipt)

    XCTAssertTrue(draft.issues.isEmpty)
  }

  func testRescanKeepsParticipants() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.addManualParticipant(named: "Sam")

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    XCTAssertEqual(rescanned.participants, previous.participants)
  }

  func testRescanKeepsIdentifierAndBackgroundStyle() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    XCTAssertEqual(rescanned.id, previous.id)
    XCTAssertEqual(rescanned.backgroundStyle, previous.backgroundStyle)
  }

  func testRescanReplacesItems() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    XCTAssertEqual(rescanned.items.map(\.description), ["Tea", "Scone"])
  }

  func testRescanReplacesPrintedTotals() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    XCTAssertEqual(rescanned.subtotal, 9)
    XCTAssertEqual(rescanned.total, 9.75)
  }

  func testRescanClearsItemAssignments() throws {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let person = previous.addManualParticipant(named: "Sam")
    let item = try XCTUnwrap(previous.items.first)
    previous.toggleAssignment(of: [person.id], to: item.id)

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    XCTAssertTrue(rescanned.items.allSatisfy { $0.participantIDs.isEmpty })
  }

  func testRescanKeepsEnteredTip() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.tip = 2

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    XCTAssertEqual(rescanned.tip, 2)
    XCTAssertNil(rescanned.tipPercentage)
  }

  func testRescanKeepsEnteredTipInTotal() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.tip = 2

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    XCTAssertEqual(rescanned.total, 11.75)
    XCTAssertTrue(rescanned.balance.isBalanced)
  }

  func testRescanKeepsChosenTipPercentage() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.setTipPercentage(20)

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    XCTAssertEqual(rescanned.tipPercentage, 20)
    XCTAssertEqual(
      rescanned.tip, ReceiptCurrency.rounded(rescanned.tipBaseAmount * 0.2, code: "USD"))
    XCTAssertTrue(rescanned.balance.isBalanced)
  }

  func testRescanPrefersPrintedTip() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.tip = 2

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(tip: 3), replacing: previous)

    XCTAssertEqual(rescanned.tip, 3)
  }

  func testRescanKeepsSplitMethod() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.adjustmentSplitMethod = .even

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    XCTAssertEqual(rescanned.adjustmentSplitMethod, .even)
  }

  func testRescanStartsIncomplete() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.complete()

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    XCTAssertFalse(rescanned.isCompleted)
  }

  private func rescannedReceipt(tip: Money = 0) -> ParsedReceipt {
    ParsedReceipt(
      subtotal: 9,
      tax: 0.75,
      tip: tip,
      total: 9.75 + tip,
      currency: "USD",
      items: [
        ReceiptItem(description: "Tea", quantity: 1, lineTotal: 4),
        ReceiptItem(description: "Scone", quantity: 1, lineTotal: 5),
      ])
  }

  func testFirstUnassignedItemIsTheFirstNoOneShares() {
    let draft = ReceiptDraft(
      receipt: ParsedReceipt(
        merchantName: "Cafe",
        items: [
          ReceiptItem(description: "Coffee", quantity: 1, lineTotal: 4.50),
          ReceiptItem(description: "Bagel", quantity: 1, lineTotal: 3),
        ]))
    let userID = draft.ownerID
    draft.toggleAssignment(of: [userID], to: draft.items[0].id)

    XCTAssertEqual(draft.firstUnassignedItemID, draft.items[1].id)
  }

  func testFirstUnassignedItemIsNilWhenEveryItemIsShared() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.toggleAssignment(of: [draft.ownerID], to: draft.items[0].id)

    XCTAssertNil(draft.firstUnassignedItemID)
  }

  func testItemSharedOnlyByARemovedPersonIsUnassigned() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.addManualParticipant(named: "Sam")
    let samID = draft.participants[1].id
    draft.toggleAssignment(of: [samID], to: draft.items[0].id)

    draft.removeParticipant(id: samID)

    XCTAssertEqual(draft.firstUnassignedItemID, draft.items[0].id)
  }
}
