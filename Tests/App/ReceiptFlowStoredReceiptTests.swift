import Foundation
import ReceiptKit
import Testing

@testable import SplitKit
@testable import open_receipt

@MainActor
struct ReceiptFlowStoredReceiptTests: ReceiptFlowTesting {
  @Test func storedSuccessfulReceiptLoadsReview() async {
    let scan = ReceiptScan(pages: [])
    let draft = ReceiptDraft(receipt: ParsedReceipt(merchantName: "Saved"), id: scan.id)
    let completed = ReceiptDocument.pending(for: scan).updating(from: draft)
    let storage = storage(document: completed)
    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id), recognitions: .testing(storage: storage))

    await model.performWork()

    #expect(model.editor?.draft.merchantName == "Saved")
    #expect(model.backgroundStyle == completed.presentation.backgroundStyle)
  }

  @Test func loadFailureCanRetrySameReceipt() async {
    let id = UUID()
    var storage = ReceiptStorageClient.unimplemented
    storage.list = { [] }
    storage.pageURLs = { _ in [] }
    storage.save = { _ in }
    storage.delete = { _ in }
    let model = ReceiptFlowModel(
      input: .storedReceipt(id), recognitions: .testing(storage: storage))

    await model.performWork()
    model.retry()

    guard case .loading(let retryID) = model.phase else {
      Issue.record("Expected loading phase")
      return
    }
    #expect(retryID == id)
  }

  @Test func preloadedReceiptOpensInReview() {
    let scan = ReceiptScan(pages: [])
    let draft = ReceiptDraft(receipt: ParsedReceipt(merchantName: "Saved"), id: scan.id)
    let completed = ReceiptDocument.pending(for: scan).updating(from: draft)

    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id, document: completed), recognitions: .testing())

    #expect(model.editor?.draft.merchantName == "Saved")
    #expect(model.workID == nil)
  }

  @Test func preloadedUnreadReceiptOpensWaitingToBeRead() {
    let scan = ReceiptScan(pages: [])

    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id, document: .pending(for: scan)), recognitions: .testing())

    #expect(model.failure?.title == "Receipt Not Read")
  }

  @Test func preloadedDocumentForAnotherReceiptIsIgnored() {
    let scan = ReceiptScan(pages: [])
    let other = ReceiptDocument.pending(for: ReceiptScan(pages: []))

    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id, document: other), recognitions: .testing())

    guard case .loading(let id) = model.phase else {
      Issue.record("Expected loading phase")
      return
    }
    #expect(id == scan.id)
  }

  @Test func storedPendingReceiptWaitsToBeRead() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id), recognitions: .testing(storage: storage))

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      Issue.record("Expected an unread receipt")
      return
    }
    #expect(failure.title == "Receipt Not Read")
    #expect(failure.allowsManualEntry)
    guard case .preparingRead(let id) = failure.retry else {
      Issue.record("Expected a read action")
      return
    }
    #expect(id == scan.id)
  }

  @Test func storedPendingReceiptDoesNotCallModel() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let parses = CallCounter()
    let parsingClient = ReceiptParsingClient { _ in
      parses.increment()
      return ParsedReceipt(merchantName: "Saved")
    }
    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id),
      recognitions: .testing(parsingClient: parsingClient, storage: storage))

    await model.performWork()

    let parseCount = parses.value
    #expect(parseCount == 0)
  }

  @Test func storedPendingReceiptUsesFreeRead() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id), recognitions: .testing(storage: storage))

    await model.performWork()

    #expect(model.failure?.usesFreeRead == true)
  }

  @Test func storedDeferredReceiptUsesNoNewFreeRead() async {
    let scan = ReceiptScan(pages: [])
    var document = ReceiptDocument.pending(for: scan)
    document.recognition.status = .failed
    document.recognition.deferredUntil = Date().addingTimeInterval(3600)
    let storage = storage(document: document)
    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id), recognitions: .testing(storage: storage))

    await model.performWork()

    #expect(model.failure?.usesFreeRead == false)
  }

  @Test func storedDeferredReceiptWaitsForReadingLimit() async {
    let scan = ReceiptScan(pages: [])
    var document = ReceiptDocument.pending(for: scan)
    document.recognition.status = .failed
    document.recognition.deferredUntil = Date().addingTimeInterval(3600)
    let storage = storage(document: document)
    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id), recognitions: .testing(storage: storage))

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      Issue.record("Expected an unread receipt")
      return
    }
    #expect(failure.title == "Waiting to Read")
  }

  @Test func readingStoredReceiptStartsRecognizing() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(scan.id), recognitions: center)
    await model.performWork()

    model.retry()
    await model.performWork()

    guard case .recognizing(let recognition) = model.phase else {
      Issue.record("Expected recognizing phase")
      return
    }
    #expect(recognition.id == scan.id)
  }

  @Test func readingStoredReceiptPrewarmsModel() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let prewarms = CallCounter()
    let parsingClient = ReceiptParsingClient(
      stream: { _, _ in ParsedReceipt(merchantName: "Saved") },
      prewarm: { prewarms.increment() })
    let center = ReceiptRecognitionCenter.testing(parsingClient: parsingClient, storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(scan.id), recognitions: center)
    await model.performWork()

    model.retry()
    await model.performWork()

    #expect(prewarms.value == 1)
  }

  @Test func openingReceiptBeingReadJoinsActiveRecognition() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(storage: storage)
    let recognition = center.recognize(scan)
    let model = ReceiptFlowModel(input: .storedReceipt(scan.id), recognitions: center)

    await model.performWork()

    guard case .recognizing(let active) = model.phase else {
      Issue.record("Expected recognizing phase")
      return
    }
    #expect(active === recognition)
  }

  @Test func storedUnreadScanWaitsToBeRead() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: unavailableClient(), storage: storage)
    let model = ReceiptFlowModel(input: .scan(scan, recognitions: center), recognitions: center)

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      Issue.record("Expected an unread receipt")
      return
    }
    #expect(failure.title == "Receipt Not Read")
    #expect(!failure.isError)
    #expect(failure.allowsManualEntry)
  }

  @Test func storedUnreadScanDoesNotCallModel() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let parses = CallCounter()
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: unavailableClient(parses: parses), storage: storage)
    let model = ReceiptFlowModel(input: .scan(scan, recognitions: center), recognitions: center)

    await model.performWork()

    let parseCount = parses.value
    #expect(parseCount == 0)
  }

  @Test func storingFailureCanRetry() async {
    let scan = ReceiptScan(pages: [])
    var storage = storage(for: scan)
    storage.create = { _, _ in throw TestError.failed }
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: unavailableClient(), storage: storage)
    let model = ReceiptFlowModel(input: .scan(scan, recognitions: center), recognitions: center)
    await model.performWork()

    model.retry()

    guard case .storing = model.phase else {
      Issue.record("Expected the scan to be stored again")
      return
    }
  }

  @Test func flowInputsWithSameReceiptAreEqual() {
    let id = UUID()

    #expect(
      ReceiptFlowInput.storedReceipt(id)
        == ReceiptFlowInput.storedReceipt(id, backgroundStyle: .mint))
  }
}
