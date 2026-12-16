import ReceiptKit
import XCTest

@testable import SplitKit
@testable import open_receipt

@MainActor
final class ReceiptFlowStoredReceiptTests: XCTestCase, ReceiptFlowTesting {
  func testStoredSuccessfulReceiptLoadsReview() async {
    let scan = ReceiptScan(pages: [])
    let draft = ReceiptDraft(receipt: ParsedReceipt(merchantName: "Saved"), id: scan.id)
    let completed = ReceiptDocument.pending(for: scan).updating(from: draft)
    let storage = storage(document: completed)
    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id), recognitions: .testing(storage: storage))

    await model.performWork()

    XCTAssertEqual(model.editor?.draft.merchantName, "Saved")
    XCTAssertEqual(model.backgroundStyle, completed.presentation.backgroundStyle)
  }

  func testLoadFailureCanRetrySameReceipt() async {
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
      return XCTFail("Expected loading phase")
    }
    XCTAssertEqual(retryID, id)
  }

  func testPreloadedReceiptOpensInReview() {
    let scan = ReceiptScan(pages: [])
    let draft = ReceiptDraft(receipt: ParsedReceipt(merchantName: "Saved"), id: scan.id)
    let completed = ReceiptDocument.pending(for: scan).updating(from: draft)

    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id, document: completed), recognitions: .testing())

    XCTAssertEqual(model.editor?.draft.merchantName, "Saved")
    XCTAssertNil(model.workID)
  }

  func testPreloadedUnreadReceiptOpensWaitingToBeRead() {
    let scan = ReceiptScan(pages: [])

    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id, document: .pending(for: scan)), recognitions: .testing())

    XCTAssertEqual(model.failure?.title, "Receipt Not Read")
  }

  func testPreloadedDocumentForAnotherReceiptIsIgnored() {
    let scan = ReceiptScan(pages: [])
    let other = ReceiptDocument.pending(for: ReceiptScan(pages: []))

    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id, document: other), recognitions: .testing())

    guard case .loading(let id) = model.phase else {
      return XCTFail("Expected loading phase")
    }
    XCTAssertEqual(id, scan.id)
  }

  func testStoredPendingReceiptWaitsToBeRead() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id), recognitions: .testing(storage: storage))

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      return XCTFail("Expected an unread receipt")
    }
    XCTAssertEqual(failure.title, "Receipt Not Read")
    XCTAssertTrue(failure.allowsManualEntry)
    guard case .preparingRead(let id) = failure.retry else {
      return XCTFail("Expected a read action")
    }
    XCTAssertEqual(id, scan.id)
  }

  func testStoredPendingReceiptDoesNotCallModel() async {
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
    XCTAssertEqual(parseCount, 0)
  }

  func testStoredPendingReceiptUsesFreeRead() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id), recognitions: .testing(storage: storage))

    await model.performWork()

    XCTAssertEqual(model.failure?.usesFreeRead, true)
  }

  func testStoredDeferredReceiptUsesNoNewFreeRead() async {
    let scan = ReceiptScan(pages: [])
    var document = ReceiptDocument.pending(for: scan)
    document.recognition.status = .failed
    document.recognition.deferredUntil = Date().addingTimeInterval(3600)
    let storage = storage(document: document)
    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id), recognitions: .testing(storage: storage))

    await model.performWork()

    XCTAssertEqual(model.failure?.usesFreeRead, false)
  }

  func testStoredDeferredReceiptWaitsForReadingLimit() async {
    let scan = ReceiptScan(pages: [])
    var document = ReceiptDocument.pending(for: scan)
    document.recognition.status = .failed
    document.recognition.deferredUntil = Date().addingTimeInterval(3600)
    let storage = storage(document: document)
    let model = ReceiptFlowModel(
      input: .storedReceipt(scan.id), recognitions: .testing(storage: storage))

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      return XCTFail("Expected an unread receipt")
    }
    XCTAssertEqual(failure.title, "Waiting to Read")
  }

  func testReadingStoredReceiptStartsRecognizing() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(scan.id), recognitions: center)
    await model.performWork()

    model.retry()
    await model.performWork()

    guard case .recognizing(let recognition) = model.phase else {
      return XCTFail("Expected recognizing phase")
    }
    XCTAssertEqual(recognition.id, scan.id)
  }

  func testReadingStoredReceiptPrewarmsModel() async {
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

    XCTAssertEqual(prewarms.value, 1)
  }

  func testOpeningReceiptBeingReadJoinsActiveRecognition() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(storage: storage)
    let recognition = center.recognize(scan)
    let model = ReceiptFlowModel(input: .storedReceipt(scan.id), recognitions: center)

    await model.performWork()

    guard case .recognizing(let active) = model.phase else {
      return XCTFail("Expected recognizing phase")
    }
    XCTAssertTrue(active === recognition)
  }

  func testStoredUnreadScanWaitsToBeRead() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: unavailableClient(), storage: storage)
    let model = ReceiptFlowModel(input: .scan(scan, recognitions: center), recognitions: center)

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      return XCTFail("Expected an unread receipt")
    }
    XCTAssertEqual(failure.title, "Receipt Not Read")
    XCTAssertFalse(failure.isError)
    XCTAssertTrue(failure.allowsManualEntry)
  }

  func testStoredUnreadScanDoesNotCallModel() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let parses = CallCounter()
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: unavailableClient(parses: parses), storage: storage)
    let model = ReceiptFlowModel(input: .scan(scan, recognitions: center), recognitions: center)

    await model.performWork()

    let parseCount = parses.value
    XCTAssertEqual(parseCount, 0)
  }

  func testStoringFailureCanRetry() async {
    let scan = ReceiptScan(pages: [])
    var storage = storage(for: scan)
    storage.create = { _, _ in throw TestError.failed }
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: unavailableClient(), storage: storage)
    let model = ReceiptFlowModel(input: .scan(scan, recognitions: center), recognitions: center)
    await model.performWork()

    model.retry()

    guard case .storing = model.phase else {
      return XCTFail("Expected the scan to be stored again")
    }
  }

  func testFlowInputsWithSameReceiptAreEqual() {
    let id = UUID()

    XCTAssertEqual(
      ReceiptFlowInput.storedReceipt(id),
      ReceiptFlowInput.storedReceipt(id, backgroundStyle: .mint))
  }
}
