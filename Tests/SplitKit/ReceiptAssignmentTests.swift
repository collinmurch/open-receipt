import Foundation
import ReceiptKit
import Testing

@testable import SplitKit

final class ReceiptAssignmentTests {
  private var draft = ReceiptDraft.fixture(items: ["Coffee": 4, "Bagel": 3, "Juice": 5])
  private var assignment = ReceiptAssignment()

  private var coffee: ReceiptDraftItem.ID { draft.items[0].id }
  private var bagel: ReceiptDraftItem.ID { draft.items[1].id }
  private var juice: ReceiptDraftItem.ID { draft.items[2].id }

  // MARK: Selecting people

  @Test func startsWithNoOneSelected() {
    #expect(!assignment.hasSelection)
  }

  @Test func togglingSelectsSomeone() {
    let alex = draft.addManualParticipant(named: "Alex").id

    assignment.toggle(alex)

    #expect(assignment.participantIDs == [alex])
  }

  @Test func togglingAgainLetsThemGo() {
    let alex = draft.addManualParticipant(named: "Alex").id
    assignment.toggle(alex)

    assignment.toggle(alex)

    #expect(!assignment.hasSelection)
  }

  @Test func clearingLetsEveryoneGo() {
    assignment.toggle(draft.addManualParticipant(named: "Alex").id)
    assignment.toggle(draft.addManualParticipant(named: "Sam").id)

    assignment.clear()

    #expect(!assignment.hasSelection)
  }

  @Test func keepingLetsGoOfSomeoneRemoved() {
    let alex = draft.addManualParticipant(named: "Alex").id
    let sam = draft.addManualParticipant(named: "Sam").id
    assignment.toggle(alex)
    assignment.toggle(sam)
    draft.removeParticipant(id: sam)

    assignment.keep(draft.participants)

    #expect(assignment.participantIDs == [alex])
  }

  @Test func itemIsAssignedWhenEveryoneSelectedSharesIt() {
    let alex = draft.addManualParticipant(named: "Alex").id
    draft.items[0].participantIDs = [alex, draft.ownerID]
    assignment.toggle(alex)

    #expect(assignment.isAssigned(draft.items[0]))
  }

  @Test func itemIsNotAssignedWhenSomeoneSelectedDoesNotShareIt() {
    let alex = draft.addManualParticipant(named: "Alex").id
    draft.items[0].participantIDs = [alex]
    assignment.toggle(alex)
    assignment.toggle(draft.ownerID)

    #expect(!assignment.isAssigned(draft.items[0]))
  }

  @Test func noItemIsAssignedWithoutSelection() {
    #expect(!assignment.isAssigned(draft.items[0]))
  }

  // MARK: Tapping items

  @Test func tappingUnsharedItemWithoutSelectionDoesNothingHere() {
    #expect(!assignment.tap(coffee, in: &draft))
    #expect(!assignment.hasSelection)
  }

  @Test func tappingUnknownItemDoesNothing() {
    #expect(!assignment.tap(UUID(), in: &draft))
  }

  @Test func tappingSharedItemWithoutSelectionSelectsItsPeople() {
    let alex = draft.addManualParticipant(named: "Alex").id
    draft.items[0].participantIDs = [alex, draft.ownerID]

    #expect(assignment.tap(coffee, in: &draft))

    #expect(assignment.participantIDs == [alex, draft.ownerID])
  }

  @Test func tappingSameItemAgainLetsItsPeopleGo() {
    let alex = draft.addManualParticipant(named: "Alex").id
    draft.items[0].participantIDs = [alex]
    _ = assignment.tap(coffee, in: &draft)

    #expect(assignment.tap(coffee, in: &draft))

    #expect(!assignment.hasSelection)
    #expect(draft.items[0].participantIDs == [alex])
  }

  @Test func tappingAnotherItemAssignsTheSelection() {
    let alex = draft.addManualParticipant(named: "Alex").id
    assignment.toggle(alex)

    #expect(assignment.tap(bagel, in: &draft))

    #expect(draft.items[1].participantIDs == [alex])
  }

  @Test func tappingAnAssignedItemUnassignsTheSelection() {
    let alex = draft.addManualParticipant(named: "Alex").id
    draft.items[1].participantIDs = [alex, draft.ownerID]
    assignment.toggle(alex)

    _ = assignment.tap(bagel, in: &draft)

    #expect(draft.items[1].participantIDs == [draft.ownerID])
  }

  @Test func tappingSeededItemAfterChangingSelectionAssignsIt() {
    let alex = draft.addManualParticipant(named: "Alex").id
    let sam = draft.addManualParticipant(named: "Sam").id
    draft.items[0].participantIDs = [alex]
    _ = assignment.tap(coffee, in: &draft)
    assignment.toggle(sam)

    _ = assignment.tap(coffee, in: &draft)

    #expect(draft.items[0].participantIDs == [alex, sam])
    #expect(assignment.participantIDs == [alex, sam])
  }

  // MARK: Sweeping

  @Test func sweepWithoutSelectionChangesNothing() {
    #expect(!assignment.sweep(to: coffee, in: &draft))
    #expect(draft.items.allSatisfy { $0.participantIDs.isEmpty })
  }

  @Test func sweepAssignsTheItemItStartsOn() {
    let alex = draft.addManualParticipant(named: "Alex").id
    assignment.toggle(alex)

    #expect(assignment.sweep(to: coffee, in: &draft))

    #expect(draft.items[0].participantIDs == [alex])
  }

  @Test func sweepAssignsEveryItemItCrosses() {
    let alex = draft.addManualParticipant(named: "Alex").id
    assignment.toggle(alex)
    _ = assignment.sweep(to: coffee, in: &draft)

    _ = assignment.sweep(to: juice, in: &draft)

    #expect(draft.items.map(\.participantIDs) == [[alex], [alex], [alex]])
  }

  @Test func sweepBackRestoresItemsItNoLongerCovers() {
    let alex = draft.addManualParticipant(named: "Alex").id
    assignment.toggle(alex)
    _ = assignment.sweep(to: coffee, in: &draft)
    _ = assignment.sweep(to: juice, in: &draft)

    _ = assignment.sweep(to: bagel, in: &draft)

    #expect(draft.items.map(\.participantIDs) == [[alex], [alex], []])
  }

  @Test func sweepStayingOnAnItemChangesNothing() {
    assignment.toggle(draft.addManualParticipant(named: "Alex").id)
    _ = assignment.sweep(to: coffee, in: &draft)

    #expect(!assignment.sweep(to: coffee, in: &draft))
  }

  @Test func endingASweepStartsTheNextOneAfresh() {
    let alex = draft.addManualParticipant(named: "Alex").id
    assignment.toggle(alex)
    _ = assignment.sweep(to: coffee, in: &draft)
    _ = assignment.sweep(to: bagel, in: &draft)
    assignment.endSweep()

    _ = assignment.sweep(to: juice, in: &draft)

    #expect(draft.items.map(\.participantIDs) == [[alex], [alex], [alex]])
  }

  @Test func sweepEndsTheSeededSelection() {
    let alex = draft.addManualParticipant(named: "Alex").id
    draft.items[0].participantIDs = [alex]
    _ = assignment.tap(coffee, in: &draft)
    _ = assignment.sweep(to: bagel, in: &draft)
    assignment.endSweep()

    _ = assignment.tap(coffee, in: &draft)

    #expect(draft.items[0].participantIDs == [])
    #expect(assignment.participantIDs == [alex])
  }
}
