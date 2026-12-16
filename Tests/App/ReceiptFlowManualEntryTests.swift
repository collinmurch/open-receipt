import ReceiptKit
import XCTest

@testable import SplitKit
@testable import open_receipt

@MainActor
final class ReceiptFlowManualEntryTests: XCTestCase, ReceiptFlowTesting {
  func testFailedRecognitionAllowsManualEntry() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      return XCTFail("Expected failed phase")
    }
    XCTAssertTrue(failure.allowsManualEntry)
  }

  func testRefusedRecognitionAllowsManualEntry() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let client = ReceiptParsingClient { _ in
      throw ReceiptParserError.refused
    }
    let center = ReceiptRecognitionCenter.testing(parsingClient: client, storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      return XCTFail("Expected failed phase")
    }
    XCTAssertTrue(failure.allowsManualEntry)
  }

  func testLoadFailureDoesNotAllowManualEntry() async {
    let id = UUID()
    var storage = storage(document: .pending(for: ReceiptScan(pages: [])))
    storage.load = { _ in throw TestError.failed }
    let model = ReceiptFlowModel(
      input: .storedReceipt(id), recognitions: .testing(storage: storage))

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      return XCTFail("Expected failed phase")
    }
    XCTAssertFalse(failure.allowsManualEntry)
  }

  func testFailedReadOffersManualEntry() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.performWork()

    XCTAssertEqual(model.failure?.manualEntryTitle, "Enter Manually")
  }

  func testEnterManuallyOpensBlankReview() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    await model.enterManually()

    XCTAssertEqual(model.editor?.draft.merchantName, "")
    XCTAssertEqual(model.editor?.draft.items.isEmpty, true)
  }

  func testEnterManuallySavesSucceededReceipt() async {
    let scan = ReceiptScan(pages: [])
    let recorder = Recorder<ReceiptDocument>()
    let storage = storage(document: .pending(for: scan), recorder: recorder)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    await model.enterManually()

    let saved = await recorder.values
    XCTAssertEqual(saved.last?.recognition.status, .succeeded)
    XCTAssertNotNil(saved.last?.receipt)
  }

  func testEnterManuallyAppliesOwner() async throws {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let people = try await PeopleFileStorage.owned(
      by: ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: failingClient(), storage: storage, people: people)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    await model.enterManually()

    XCTAssertEqual(model.editor?.draft.currentUser?.displayName, "Alex")
  }

  func testEnterManuallyKeepsScanPagesForRescan() async {
    let scan = ReceiptScan(pages: [])
    var pending = ReceiptDocument.pending(for: scan)
    pending.scan.pages = [
      ReceiptDocument.Page(id: UUID(), file: "pages/page.heic", mediaType: "image/heic")
    ]
    let storage = storage(document: pending)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    await model.enterManually()

    XCTAssertEqual(model.pages, pending.scan.pages)
    XCTAssertTrue(model.needsRescan)
  }

  func testEnterManuallyAfterFailedRescanKeepsStoredValues() async {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let recorder = Recorder<ReceiptDocument>()
    let storage = storage(document: document, recorder: recorder)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(document.id), recognitions: center)
    await model.performWork()
    model.rescan()
    await model.performWork()
    await model.performWork()
    let savesBeforeManualEntry = await recorder.values.count

    await model.enterManually()

    XCTAssertEqual(model.editor?.draft.merchantName, "Saved")
    let savesAfterManualEntry = await recorder.values.count
    XCTAssertEqual(savesAfterManualEntry, savesBeforeManualEntry)
  }

  func testEnterManuallyLoadFailureStaysFailed() async {
    let scan = ReceiptScan(pages: [])
    var storage = storage(for: scan)
    storage.load = { _ in throw TestError.failed }
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    await model.enterManually()

    guard case .failed(let failure) = model.phase else {
      return XCTFail("Expected failed phase")
    }
    XCTAssertTrue(failure.allowsManualEntry)
  }

  func testStoredUnreadScanCanBeEnteredManually() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: unavailableClient(), storage: storage)
    let model = ReceiptFlowModel(input: .scan(scan, recognitions: center), recognitions: center)
    await model.performWork()

    await model.enterManually()

    XCTAssertNotNil(model.editor)
  }

  func testStoppingReadWaitingForConnectionOpensBlankReview() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: offlineClient(), storage: storage, connectivity: .offline)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.stopReadingAndEnterManually()

    XCTAssertNotNil(model.editor)
    XCTAssertNil(center.recognition(for: scan.id))
  }

  func testStoppingRescanWaitingForConnectionKeepsStoredValues() async {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let storage = storage(document: document)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: offlineClient(), storage: storage, connectivity: .offline)
    let model = ReceiptFlowModel(input: .storedReceipt(document.id), recognitions: center)
    await model.performWork()
    model.rescan()
    await model.performWork()

    await model.stopReadingAndEnterManually()

    XCTAssertEqual(model.editor?.draft.merchantName, "Saved")
  }

  func testStoppedReadDoesNotShowFailure() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: offlineClient(), storage: storage, connectivity: .offline)
    let recognition = center.recognize(scan)
    let model = ReceiptFlowModel(input: .recognition(recognition), recognitions: center)
    let work = Task { await model.performWork() }

    await center.cancel(recognition)
    await work.value

    guard case .recognizing = model.phase else {
      return XCTFail("Expected the stopped read to leave the phase alone")
    }
  }

  func testReadReceiptDoesNotStartInEditing() async {
    let model = await reviewingModel(merchantName: "Cafe")

    XCTAssertFalse(model.startsInEditing)
  }

  func testEnteringUnreadReceiptManuallyStartsInEditing() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    await model.enterManually()

    XCTAssertTrue(model.startsInEditing)
  }

  func testStoppingReadToEnterManuallyStartsInEditing() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: offlineClient(), storage: storage, connectivity: .offline)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.stopReadingAndEnterManually()

    XCTAssertTrue(model.startsInEditing)
  }

  func testReturningFromFailedRescanDoesNotStartInEditing() async {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let storage = storage(document: document)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(document.id), recognitions: center)
    await model.performWork()
    model.rescan()
    await model.performWork()
    await model.performWork()

    await model.enterManually()

    XCTAssertFalse(model.startsInEditing)
  }
}
