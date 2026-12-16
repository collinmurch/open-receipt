import XCTest

@testable import SplitKit
@testable import open_receipt

@MainActor
final class ReceiptFlowCreateTests: XCTestCase, ReceiptFlowTesting {
  func testCreateInputStartsInCreatingPhase() {
    let id = UUID()
    let model = ReceiptFlowModel(input: .create(id: id), recognitions: .testing())

    guard case .creating(let creatingID) = model.phase else {
      return XCTFail("Expected creating phase")
    }
    XCTAssertEqual(creatingID, id)
  }

  func testCreateInputCreatesBlankReviewDraft() async throws {
    let id = UUID()
    let document = blankDocument(id: id)
    let storage = storage(document: document)
    let model = ReceiptFlowModel(input: .create(id: id), recognitions: .testing(storage: storage))

    await model.performWork()

    let draft = try XCTUnwrap(model.editor?.draft)
    XCTAssertEqual(model.document?.id, id)
    XCTAssertEqual(model.document?.scan.source, .manual)
    XCTAssertEqual(draft.merchantName, "")
    XCTAssertTrue(draft.items.isEmpty)
  }

  func testCreateInputAppliesOwner() async throws {
    let id = UUID()
    let storage = storage(document: blankDocument(id: id))
    let people = try await PeopleFileStorage.owned(
      by: ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))
    let model = ReceiptFlowModel(
      input: .create(id: id), recognitions: .testing(storage: storage, people: people))

    await model.performWork()

    XCTAssertEqual(
      model.editor?.draft.currentUser?.source, .currentUser(contactIdentifier: "me"))
    XCTAssertEqual(model.editor?.draft.currentUser?.displayName, "Alex")
  }

  func testCreateInputWithoutOwnerKeepsDefaultName() async {
    let id = UUID()
    let storage = storage(document: blankDocument(id: id))
    let model = ReceiptFlowModel(input: .create(id: id), recognitions: .testing(storage: storage))

    await model.performWork()

    XCTAssertEqual(model.editor?.draft.currentUser?.displayName, "Me")
  }

  func testCreateInputUsesSuppliedBackgroundStyle() {
    let model = ReceiptFlowModel(input: .create(backgroundStyle: .peach), recognitions: .testing())

    XCTAssertEqual(model.backgroundStyle, .peach)
  }

  func testCreatedReceiptStartsInEditing() async {
    let id = UUID()
    let storage = storage(document: blankDocument(id: id))
    let model = ReceiptFlowModel(input: .create(id: id), recognitions: .testing(storage: storage))

    await model.performWork()

    XCTAssertTrue(model.startsInEditing)
  }
}
