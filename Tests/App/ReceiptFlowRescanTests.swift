import Foundation
import Testing

@testable import SplitKit
@testable import open_receipt

@MainActor
struct ReceiptFlowRescanTests: ReceiptFlowTesting {
  @Test func rescanWithoutPageChangesStaysInReview() async {
    let document = recognizedDocument(pageCount: 1, recognizedCount: 1)
    let storage = storage(document: document)
    let model = ReceiptFlowModel(
      input: .storedReceipt(document.id), recognitions: .testing(storage: storage))
    await model.performWork()

    model.rescan()

    #expect(model.editor != nil)
  }

  @Test func rescanAfterPageChangesStartsRescanning() async {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let storage = storage(document: document)
    let model = ReceiptFlowModel(
      input: .storedReceipt(document.id), recognitions: .testing(storage: storage))
    await model.performWork()

    model.rescan()

    guard case .rescanning = model.phase else {
      Issue.record("Expected rescanning phase")
      return
    }
  }

  @Test func rescanReadsReceiptAgain() async throws {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let storage = storage(document: document)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: rescanningClient(), storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(document.id), recognitions: center)
    await model.performWork()

    model.rescan()
    await model.performWork()
    await model.performWork()

    #expect(try #require(model.editor?.draft).merchantName == "Rescanned")
  }

  @Test func rescanRecordsRecognizedPages() async {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let storage = storage(document: document)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: rescanningClient(), storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(document.id), recognitions: center)
    await model.performWork()

    model.rescan()
    await model.performWork()
    await model.performWork()

    #expect(model.editor != nil)
    #expect(!model.needsRescan)
  }

  @Test func failedRescanDoesNotMarkReceiptFailed() async {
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
      Issue.record("Expected failed phase")
      return
    }
    let saved = await recorder.values
    #expect(saved.allSatisfy { $0.recognition.status == .succeeded })
  }

  @Test func failedRescanReturnsToReceipt() async {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let storage = storage(document: document)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(document.id), recognitions: center)
    await model.performWork()

    model.rescan()
    await model.performWork()
    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      Issue.record("Expected failed phase")
      return
    }
    #expect(failure.title == "Couldn’t Read Receipt Again")
    #expect(failure.manualEntryTitle == "Back to Receipt")
  }

  @Test func addingPagesUpdatesReviewedPages() async throws {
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

    #expect(model.pages == updated.scan.pages)
    #expect(model.needsRescan)
  }
}
