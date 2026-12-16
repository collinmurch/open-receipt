import ReceiptKit
import XCTest

@testable import SplitKit

final class ReceiptAssignmentTests: XCTestCase {
  private var draft = ReceiptDraft.fixture(items: ["Coffee": 4, "Bagel": 3, "Juice": 5])
  private var assignment = ReceiptAssignment()

  private var coffee: ReceiptDraftItem.ID { draft.items[0].id }
  private var bagel: ReceiptDraftItem.ID { draft.items[1].id }
  private var juice: ReceiptDraftItem.ID { draft.items[2].id }

  // MARK: Selecting people

  func testStartsWithNoOneSelected() {
    XCTAssertFalse(assignment.hasSelection)
  }

  func testTogglingSelectsSomeone() {
    let alex = draft.addManualParticipant(named: "Alex").id

    assignment.toggle(alex)

    XCTAssertEqual(assignment.participantIDs, [alex])
  }

  func testTogglingAgainLetsThemGo() {
    let alex = draft.addManualParticipant(named: "Alex").id
    assignment.toggle(alex)

    assignment.toggle(alex)

    XCTAssertFalse(assignment.hasSelection)
  }

  func testClearingLetsEveryoneGo() {
    assignment.toggle(draft.addManualParticipant(named: "Alex").id)
    assignment.toggle(draft.addManualParticipant(named: "Sam").id)

    assignment.clear()

    XCTAssertFalse(assignment.hasSelection)
  }

  func testKeepingLetsGoOfSomeoneRemoved() {
    let alex = draft.addManualParticipant(named: "Alex").id
    let sam = draft.addManualParticipant(named: "Sam").id
    assignment.toggle(alex)
    assignment.toggle(sam)
    draft.removeParticipant(id: sam)

    assignment.keep(draft.participants)

    XCTAssertEqual(assignment.participantIDs, [alex])
  }

  func testItemIsAssignedWhenEveryoneSelectedSharesIt() {
    let alex = draft.addManualParticipant(named: "Alex").id
    draft.items[0].participantIDs = [alex, draft.ownerID]
    assignment.toggle(alex)

    XCTAssertTrue(assignment.isAssigned(draft.items[0]))
  }

  func testItemIsNotAssignedWhenSomeoneSelectedDoesNotShareIt() {
    let alex = draft.addManualParticipant(named: "Alex").id
    draft.items[0].participantIDs = [alex]
    assignment.toggle(alex)
    assignment.toggle(draft.ownerID)

    XCTAssertFalse(assignment.isAssigned(draft.items[0]))
  }

  func testNoItemIsAssignedWithoutSelection() {
    XCTAssertFalse(assignment.isAssigned(draft.items[0]))
  }

  // MARK: Tapping items

  func testTappingUnsharedItemWithoutSelectionDoesNothingHere() {
    XCTAssertFalse(assignment.tap(coffee, in: &draft))
    XCTAssertFalse(assignment.hasSelection)
  }

  func testTappingUnknownItemDoesNothing() {
    XCTAssertFalse(assignment.tap(UUID(), in: &draft))
  }

  func testTappingSharedItemWithoutSelectionSelectsItsPeople() {
    let alex = draft.addManualParticipant(named: "Alex").id
    draft.items[0].participantIDs = [alex, draft.ownerID]

    XCTAssertTrue(assignment.tap(coffee, in: &draft))

    XCTAssertEqual(assignment.participantIDs, [alex, draft.ownerID])
  }

  func testTappingSameItemAgainLetsItsPeopleGo() {
    let alex = draft.addManualParticipant(named: "Alex").id
    draft.items[0].participantIDs = [alex]
    _ = assignment.tap(coffee, in: &draft)

    XCTAssertTrue(assignment.tap(coffee, in: &draft))

    XCTAssertFalse(assignment.hasSelection)
    XCTAssertEqual(draft.items[0].participantIDs, [alex])
  }

  func testTappingAnotherItemAssignsTheSelection() {
    let alex = draft.addManualParticipant(named: "Alex").id
    assignment.toggle(alex)

    XCTAssertTrue(assignment.tap(bagel, in: &draft))

    XCTAssertEqual(draft.items[1].participantIDs, [alex])
  }

  func testTappingAnAssignedItemUnassignsTheSelection() {
    let alex = draft.addManualParticipant(named: "Alex").id
    draft.items[1].participantIDs = [alex, draft.ownerID]
    assignment.toggle(alex)

    _ = assignment.tap(bagel, in: &draft)

    XCTAssertEqual(draft.items[1].participantIDs, [draft.ownerID])
  }

  func testTappingSeededItemAfterChangingSelectionAssignsIt() {
    let alex = draft.addManualParticipant(named: "Alex").id
    let sam = draft.addManualParticipant(named: "Sam").id
    draft.items[0].participantIDs = [alex]
    _ = assignment.tap(coffee, in: &draft)
    assignment.toggle(sam)

    _ = assignment.tap(coffee, in: &draft)

    XCTAssertEqual(draft.items[0].participantIDs, [alex, sam])
    XCTAssertEqual(assignment.participantIDs, [alex, sam])
  }

  // MARK: Sweeping

  func testSweepWithoutSelectionChangesNothing() {
    XCTAssertFalse(assignment.sweep(to: coffee, in: &draft))
    XCTAssertTrue(draft.items.allSatisfy(\.participantIDs.isEmpty))
  }

  func testSweepAssignsTheItemItStartsOn() {
    let alex = draft.addManualParticipant(named: "Alex").id
    assignment.toggle(alex)

    XCTAssertTrue(assignment.sweep(to: coffee, in: &draft))

    XCTAssertEqual(draft.items[0].participantIDs, [alex])
  }

  func testSweepAssignsEveryItemItCrosses() {
    let alex = draft.addManualParticipant(named: "Alex").id
    assignment.toggle(alex)
    _ = assignment.sweep(to: coffee, in: &draft)

    _ = assignment.sweep(to: juice, in: &draft)

    XCTAssertEqual(draft.items.map(\.participantIDs), [[alex], [alex], [alex]])
  }

  func testSweepBackRestoresItemsItNoLongerCovers() {
    let alex = draft.addManualParticipant(named: "Alex").id
    assignment.toggle(alex)
    _ = assignment.sweep(to: coffee, in: &draft)
    _ = assignment.sweep(to: juice, in: &draft)

    _ = assignment.sweep(to: bagel, in: &draft)

    XCTAssertEqual(draft.items.map(\.participantIDs), [[alex], [alex], []])
  }

  func testSweepStayingOnAnItemChangesNothing() {
    assignment.toggle(draft.addManualParticipant(named: "Alex").id)
    _ = assignment.sweep(to: coffee, in: &draft)

    XCTAssertFalse(assignment.sweep(to: coffee, in: &draft))
  }

  func testEndingASweepStartsTheNextOneAfresh() {
    let alex = draft.addManualParticipant(named: "Alex").id
    assignment.toggle(alex)
    _ = assignment.sweep(to: coffee, in: &draft)
    _ = assignment.sweep(to: bagel, in: &draft)
    assignment.endSweep()

    _ = assignment.sweep(to: juice, in: &draft)

    XCTAssertEqual(draft.items.map(\.participantIDs), [[alex], [alex], [alex]])
  }

  func testSweepEndsTheSeededSelection() {
    let alex = draft.addManualParticipant(named: "Alex").id
    draft.items[0].participantIDs = [alex]
    _ = assignment.tap(coffee, in: &draft)
    _ = assignment.sweep(to: bagel, in: &draft)
    assignment.endSweep()

    _ = assignment.tap(coffee, in: &draft)

    XCTAssertEqual(draft.items[0].participantIDs, [])
    XCTAssertEqual(assignment.participantIDs, [alex])
  }
}
