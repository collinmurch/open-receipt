import XCTest

@testable import SplitKit
@testable import open_receipt

@MainActor
final class ReceiptFlowRescanTests: XCTestCase, ReceiptFlowTesting {
  func testRescanWithoutPageChangesStaysInReview() async {
    let document = recognizedDocument(pageCount: 1, recognizedCount: 1)
    let storage = storage(document: document)
    let model = ReceiptFlowModel(
      input: .storedReceipt(document.id), recognitions: .testing(storage: storage))
    await model.performWork()

    model.rescan()

    XCTAssertNotNil(model.editor)
  }

  func testRescanAfterPageChangesStartsRescanning() async {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let storage = storage(document: document)
    let model = ReceiptFlowModel(
      input: .storedReceipt(document.id), recognitions: .testing(storage: storage))
    await model.performWork()

    model.rescan()

    guard case .rescanning = model.phase else {
      return XCTFail("Expected rescanning phase")
    }
  }

  func testRescanReadsReceiptAgain() async throws {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let storage = storage(document: document)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: rescanningClient(), storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(document.id), recognitions: center)
    await model.performWork()

    model.rescan()
    await model.performWork()
    await model.performWork()

    XCTAssertEqual(try XCTUnwrap(model.editor?.draft).merchantName, "Rescanned")
  }

  func testRescanRecordsRecognizedPages() async {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let storage = storage(document: document)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: rescanningClient(), storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(document.id), recognitions: center)
    await model.performWork()

    model.rescan()
    await model.performWork()
    await model.performWork()

    XCTAssertNotNil(model.editor)
    XCTAssertFalse(model.needsRescan)
  }

  func testFailedRescanDoesNotMarkReceiptFailed() async {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let recorder = Recorder<ReceiptDocument>()
    let storage = storage(document: document, recorder: recorder)
    let failingClient = ReceiptParsingClient { _ in
      throw TestError.failed
    }
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient, storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(document.id), recognitions: center)
    await model.performWork()

    model.rescan()
    await model.performWork()
    await model.performWork()

    guard case .failed = model.phase else {
      return XCTFail("Expected failed phase")
    }
    let saved = await recorder.values
    XCTAssertTrue(saved.allSatisfy { $0.recognition.status == .succeeded })
  }

  func testFailedRescanReturnsToReceipt() async {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let storage = storage(document: document)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(document.id), recognitions: center)
    await model.performWork()

    model.rescan()
    await model.performWork()
    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      return XCTFail("Expected failed phase")
    }
    XCTAssertEqual(failure.title, "Couldn’t Read Receipt Again")
    XCTAssertEqual(failure.manualEntryTitle, "Back to Receipt")
  }

  func testAddingPagesUpdatesReviewedPages() async throws {
    let document = recognizedDocument(pageCount: 1, recognizedCount: 1)
    var updated = document
    updated.scan.pages.append(
      ReceiptDocument.Page(id: UUID(), file: "pages/added.heic", mediaType: "image/heic"))
    var storage = storage(document: document)
    storage.addPages = { [updated] _, _ in updated }
    let model = ReceiptFlowModel(
      input: .storedReceipt(document.id), recognitions: .testing(storage: storage))
    await model.performWork()

    try await model.addPages([])

    XCTAssertEqual(model.pages, updated.scan.pages)
    XCTAssertTrue(model.needsRescan)
  }
}
