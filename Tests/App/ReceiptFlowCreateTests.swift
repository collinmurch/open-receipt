import Foundation
import Testing

@testable import SplitKit
@testable import open_receipt

@MainActor
struct ReceiptFlowCreateTests: ReceiptFlowTesting {
  @Test func createInputStartsInCreatingPhase() {
    let id = UUID()
    let model = ReceiptFlowModel(input: .create(id: id), recognitions: .testing())

    guard case .creating(let creatingID) = model.phase else {
      Issue.record("Expected creating phase")
      return
    }
    #expect(creatingID == id)
  }

  @Test func createInputCreatesBlankReviewDraft() async throws {
    let id = UUID()
    let document = blankDocument(id: id)
    let storage = storage(document: document)
    let model = ReceiptFlowModel(input: .create(id: id), recognitions: .testing(storage: storage))

    await model.performWork()

    let draft = try #require(model.editor?.draft)
    #expect(model.document?.id == id)
    #expect(model.document?.scan.source == .manual)
    #expect(draft.merchantName == "")
    #expect(draft.items.isEmpty)
  }

  @Test func createInputAppliesOwner() async throws {
    let id = UUID()
    let storage = storage(document: blankDocument(id: id))
    let people = try await PeopleFileStorage.owned(
      by: ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))
    let model = ReceiptFlowModel(
      input: .create(id: id), recognitions: .testing(storage: storage, people: people))

    await model.performWork()

    #expect(model.editor?.draft.currentUser?.source == .currentUser(contactIdentifier: "me"))
    #expect(model.editor?.draft.currentUser?.displayName == "Alex")
  }

  @Test func createInputWithoutOwnerKeepsDefaultName() async {
    let id = UUID()
    let storage = storage(document: blankDocument(id: id))
    let model = ReceiptFlowModel(input: .create(id: id), recognitions: .testing(storage: storage))

    await model.performWork()

    #expect(model.editor?.draft.currentUser?.displayName == "Me")
  }

  @Test func createInputUsesSuppliedBackgroundStyle() {
    let model = ReceiptFlowModel(input: .create(backgroundStyle: .peach), recognitions: .testing())

    #expect(model.backgroundStyle == .peach)
  }

  @Test func createdReceiptStartsInEditing() async {
    let id = UUID()
    let storage = storage(document: blankDocument(id: id))
    let model = ReceiptFlowModel(input: .create(id: id), recognitions: .testing(storage: storage))

    await model.performWork()

    #expect(model.startsInEditing)
  }
}
