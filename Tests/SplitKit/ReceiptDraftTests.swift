import Foundation
import ReceiptKit
import Testing

@testable import SplitKit

struct ReceiptDraftTests {
  @Test func newDraftStartsWithCurrentUser() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    #expect(draft.participants.count == 1)
    #expect(draft.participants.first?.source == .currentUser(contactIdentifier: nil))
    #expect(draft.participants.first?.displayName == "Me")
  }

  @Test func newDraftStartsWithOwner() {
    let draft = ReceiptDraft(
      receipt: ParsedReceipt(),
      owner: ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    #expect(draft.currentUser?.source == .currentUser(contactIdentifier: "me"))
    #expect(draft.currentUser?.displayName == "Alex")
  }

  @Test func newDraftSplitsAsPreferred() {
    var preferences = ReceiptPreferences.standard
    preferences.adjustmentSplitMethod = .even

    let draft = ReceiptDraft(receipt: ParsedReceipt(), preferences: preferences)

    #expect(draft.adjustmentSplitMethod == .even)
  }

  @Test func newDraftOrdersAdjustmentsByPreferredTipBase() {
    var preferences = ReceiptPreferences.standard
    preferences.tipBase = .afterTax

    let draft = ReceiptDraft(receipt: ParsedReceipt(), preferences: preferences)

    #expect(draft.adjustmentOrder == ReceiptTotalAdjustment.order(tipBase: .afterTax))
  }

  @Test func draftWithoutValidCurrencyShowsPreferredOne() {
    var preferences = ReceiptPreferences.standard
    preferences.currency = "EUR"

    let draft = ReceiptDraft(receipt: ParsedReceipt(currency: "euro"), preferences: preferences)

    #expect(draft.displayCurrency == "EUR")
  }

  @Test func setOwnerUpdatesCurrentUser() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let currentUserID = draft.currentUser?.id

    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    #expect(draft.currentUser?.id == currentUserID)
    #expect(draft.currentUser?.source == .currentUser(contactIdentifier: "me"))
    #expect(draft.currentUser?.displayName == "Alex")
  }

  @Test func setOwnerKeepsCurrentUserAssignments() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let currentUserID = try #require(draft.currentUser?.id)
    draft.items[0].participantIDs = [currentUserID]

    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    #expect(draft.items[0].participantIDs == [currentUserID])
  }

  @Test func setOwnerChangesTheDraft() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let before = draft

    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    #expect(draft != before)
  }

  @Test func clearingOwnerRestoresDefaultName() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    draft.setOwner(nil)

    #expect(draft.currentUser?.source == .currentUser(contactIdentifier: nil))
    #expect(draft.currentUser?.displayName == "Me")
  }

  @Test func ownerIsNotMatchedAsContactParticipant() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.setOwner(ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))

    #expect(draft.participant(forContactIdentifier: "me") == nil)
  }

  @Test func newDraftConvertsReceiptItems() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    #expect(draft.items.count == 1)
    #expect(draft.items.first?.description == "Coffee")
    #expect(draft.items.first?.lineTotal == 4.50)
    #expect(draft.items.first?.participantIDs == [])
  }

  @Test func newDraftTreatsZeroAdjustmentsAsMissing() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    #expect(draft.adjustments.isEmpty)
  }

  @Test func newDraftKeepsSelectedBackgroundStyle() {
    let draft = ReceiptDraft(
      receipt: ParsedReceipt(total: 4.50),
      backgroundStyle: .peach)

    #expect(draft.backgroundStyle == .peach)
  }

  @Test func newDraftIncludesNonzeroTax() {
    let receipt = ParsedReceipt(subtotal: 4.50, tax: 0.50, total: 5)

    let draft = ReceiptDraft(receipt: receipt)

    #expect(draft.adjustments.contains(.tax))
  }

  @Test func personIsDeduplicatedByIdentifier() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let person = Person.fixture(name: "Sam Lee", contactIdentifier: "contact-1")

    draft.addPerson(person)
    draft.addPerson(person)

    #expect(draft.participants.count == 2)
  }

  @Test func personSnapshotUpdatesWhenAddedAgain() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    var person = Person.fixture(name: "Sam Lee", contactIdentifier: "contact-1")
    draft.addPerson(person)

    person.displayName = "Samantha Lee"
    draft.addPerson(person)

    #expect(draft.participant(forContactIdentifier: "contact-1")?.displayName == "Samantha Lee")
  }

  @Test func currentUserCannotBeRemoved() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    draft.removeParticipant(id: draft.ownerID)

    #expect(draft.participants.count == 1)
  }

  @Test func removingParticipantClearsItemAssignments() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    draft.items[0].participantIDs.insert(participant.id)

    draft.removeParticipant(id: participant.id)

    #expect(draft.items[0].participantIDs.isEmpty)
  }

  @Test func toggleAssignmentAddsMultipleParticipants() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    let itemID = try #require(draft.items.first?.id)

    draft.toggleAssignment(of: [draft.ownerID, participant.id], to: itemID)

    #expect(draft.items[0].participantIDs == [draft.ownerID, participant.id])
  }

  @Test func toggleAssignmentRemovesSelectedParticipantsWhenAllAreAssigned() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let itemID = try #require(draft.items.first?.id)
    draft.items[0].participantIDs = [draft.ownerID]

    draft.toggleAssignment(of: [draft.ownerID], to: itemID)

    #expect(draft.items[0].participantIDs.isEmpty)
  }

  @Test func toggleAssignmentCompletesPartialSelection() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    let itemID = try #require(draft.items.first?.id)
    draft.items[0].participantIDs = [draft.ownerID]

    draft.toggleAssignment(of: [draft.ownerID, participant.id], to: itemID)

    #expect(draft.items[0].participantIDs == [draft.ownerID, participant.id])
  }

  @Test func toggleAssignmentIgnoresRemovedParticipant() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    let itemID = try #require(draft.items.first?.id)
    draft.removeParticipant(id: participant.id)

    draft.toggleAssignment(of: [participant.id], to: itemID)

    #expect(draft.items[0].participantIDs.isEmpty)
  }

  @Test func clearAssignmentsRemovesEveryoneFromItem() throws {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    let itemID = try #require(draft.items.first?.id)
    draft.items[0].participantIDs = [draft.ownerID, participant.id]

    draft.clearAssignments(of: itemID)

    #expect(draft.items[0].participantIDs.isEmpty)
  }

  @Test func clearAssignmentsLeavesOtherItemsAssigned() {
    var draft = ReceiptDraft(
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

    #expect(draft.items[1].participantIDs == [draft.ownerID])
  }

  @Test func newDraftIsNotCompleted() {
    let draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    #expect(!draft.isCompleted)
  }

  @Test func completingTwiceIsTheSameAsCompletingOnce() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.complete()
    let completed = draft

    draft.complete()

    #expect(draft.isCompleted)
    #expect(draft == completed)
  }

  @Test func recordingRequestStoresDateForParticipant() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    let date = Date(timeIntervalSince1970: 1_700_000_000)

    draft.recordRequest(for: participant.id, at: date)

    #expect(draft.participants.first { $0.id == participant.id }?.lastRequestedAt == date)
  }

  @Test func recordingRequestChangesTheDraft() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let participant = draft.addManualParticipant(named: "Jordan")
    let before = draft

    draft.recordRequest(for: participant.id)

    #expect(draft != before)
  }

  @Test func recordingRequestIgnoresUnknownParticipant() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let before = draft

    draft.recordRequest(for: UUID())

    #expect(draft == before)
  }

  @Test func issuesUpdateAfterCurrencyIsFixed() {
    let receipt = ParsedReceipt(
      merchantName: "Cafe",
      subtotal: 4.50,
      total: 4.50,
      currency: "US")
    var draft = ReceiptDraft(receipt: receipt)

    draft.currency = "USD"

    #expect(!draft.issues.contains(.invalidCurrency))
  }

  @Test func issuesRefreshAfterEditFollowingRead() {
    var draft = ReceiptDraft(receipt: ParsedReceipt(merchantName: "Cafe", total: 4.50))
    #expect(!draft.issues.contains(.invalidCurrency))

    draft.currency = "US"

    #expect(draft.issues.contains(.invalidCurrency))
  }

  @Test func totalsThatDontAddUpAreNotAnIssue() {
    let receipt = ParsedReceipt(
      merchantName: "Cafe",
      subtotal: 10,
      tax: 1,
      total: 20)
    let draft = ReceiptDraft(receipt: receipt)

    #expect(draft.issues.isEmpty)
  }

  @Test func rescanKeepsParticipants() {
    var previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.addManualParticipant(named: "Sam")

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    #expect(rescanned.participants == previous.participants)
  }

  @Test func rescanKeepsIdentifierAndBackgroundStyle() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    #expect(rescanned.id == previous.id)
    #expect(rescanned.backgroundStyle == previous.backgroundStyle)
  }

  @Test func rescanReplacesItems() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    #expect(rescanned.items.map(\.description) == ["Tea", "Scone"])
  }

  @Test func rescanReplacesPrintedTotals() {
    let previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    #expect(rescanned.subtotal == 9)
    #expect(rescanned.total == 9.75)
  }

  @Test func rescanClearsItemAssignments() throws {
    var previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    let person = previous.addManualParticipant(named: "Sam")
    let item = try #require(previous.items.first)
    previous.toggleAssignment(of: [person.id], to: item.id)

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    #expect(rescanned.items.allSatisfy { $0.participantIDs.isEmpty })
  }

  @Test func rescanKeepsEnteredTip() {
    var previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.tip = 2

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    #expect(rescanned.tip == 2)
    #expect(rescanned.tipPercentage == nil)
  }

  @Test func rescanKeepsEnteredTipInTotal() {
    var previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.tip = 2

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    #expect(rescanned.total == 11.75)
    #expect(rescanned.balance.isBalanced)
  }

  @Test func rescanKeepsChosenTipPercentage() {
    var previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.setTipPercentage(20)

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    #expect(rescanned.tipPercentage == 20)
    #expect(rescanned.tip == ReceiptCurrency.rounded(rescanned.tipBaseAmount * 0.2, code: "USD"))
    #expect(rescanned.balance.isBalanced)
  }

  @Test func rescanPrefersPrintedTip() {
    var previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.tip = 2

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(tip: 3), replacing: previous)

    #expect(rescanned.tip == 3)
  }

  @Test func rescanKeepsSplitMethod() {
    var previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.adjustmentSplitMethod = .even

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    #expect(rescanned.adjustmentSplitMethod == .even)
  }

  @Test func rescanStartsIncomplete() {
    var previous = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    previous.complete()

    let rescanned = ReceiptDraft(receipt: rescannedReceipt(), replacing: previous)

    #expect(!rescanned.isCompleted)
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

  @Test func firstUnassignedItemIsTheFirstNoOneShares() {
    var draft = ReceiptDraft(
      receipt: ParsedReceipt(
        merchantName: "Cafe",
        items: [
          ReceiptItem(description: "Coffee", quantity: 1, lineTotal: 4.50),
          ReceiptItem(description: "Bagel", quantity: 1, lineTotal: 3),
        ]))
    let userID = draft.ownerID
    draft.toggleAssignment(of: [userID], to: draft.items[0].id)

    #expect(draft.firstUnassignedItemID == draft.items[1].id)
  }

  @Test func firstUnassignedItemIsNilWhenEveryItemIsShared() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.toggleAssignment(of: [draft.ownerID], to: draft.items[0].id)

    #expect(draft.firstUnassignedItemID == nil)
  }

  @Test func itemSharedOnlyByARemovedPersonIsUnassigned() {
    var draft = ReceiptDraft.fixture(items: ["Coffee": 4.5])
    draft.addManualParticipant(named: "Sam")
    let samID = draft.participants[1].id
    draft.toggleAssignment(of: [samID], to: draft.items[0].id)

    draft.removeParticipant(id: samID)

    #expect(draft.firstUnassignedItemID == draft.items[0].id)
  }
}
