import Foundation
import ReceiptKit
import Testing

@testable import SplitKit
@testable import open_receipt

@MainActor
struct ReceiptFlowManualEntryTests: ReceiptFlowTesting {
  @Test func failedRecognitionAllowsManualEntry() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      Issue.record("Expected failed phase")
      return
    }
    #expect(failure.allowsManualEntry)
  }

  @Test func refusedRecognitionAllowsManualEntry() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let client = ReceiptParsingClient { _ in
      throw ReceiptParserError.refused
    }
    let center = ReceiptRecognitionCenter.testing(parsingClient: client, storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      Issue.record("Expected failed phase")
      return
    }
    #expect(failure.allowsManualEntry)
  }

  @Test func loadFailureDoesNotAllowManualEntry() async {
    let id = UUID()
    var storage = storage(document: .pending(for: ReceiptScan(pages: [])))
    storage.load = { _ in throw TestError.failed }
    let model = ReceiptFlowModel(
      input: .storedReceipt(id), recognitions: .testing(storage: storage))

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      Issue.record("Expected failed phase")
      return
    }
    #expect(!failure.allowsManualEntry)
  }

  @Test func failedReadOffersManualEntry() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.performWork()

    #expect(model.failure?.manualEntryTitle == "Enter Manually")
  }

  @Test func enterManuallyOpensBlankReview() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    await model.enterManually()

    #expect(model.editor?.draft.merchantName == "")
    #expect(model.editor?.draft.items.isEmpty == true)
  }

  @Test func enterManuallySavesSucceededReceipt() async {
    let scan = ReceiptScan(pages: [])
    let recorder = Recorder<ReceiptDocument>()
    let storage = storage(document: .pending(for: scan), recorder: recorder)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    await model.enterManually()

    let saved = await recorder.values
    #expect(saved.last?.recognition.status == .succeeded)
    #expect(saved.last?.receipt != nil)
  }

  @Test func enterManuallyAppliesOwner() async throws {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let people = try await PeopleFileStorage.owned(
      by: ReceiptOwner(contactIdentifier: "me", displayName: "Alex"))
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: failingClient(), storage: storage, people: people)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    await model.enterManually()

    #expect(model.editor?.draft.currentUser?.displayName == "Alex")
  }

  @Test func enterManuallyKeepsScanPagesForRescan() async {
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

    #expect(model.pages == pending.scan.pages)
    #expect(model.needsRescan)
  }

  @Test func enterManuallyAfterFailedRescanKeepsStoredValues() async {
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

    #expect(model.editor?.draft.merchantName == "Saved")
    let savesAfterManualEntry = await recorder.values.count
    #expect(savesAfterManualEntry == savesBeforeManualEntry)
  }

  @Test func enterManuallyLoadFailureStaysFailed() async {
    let scan = ReceiptScan(pages: [])
    var storage = storage(for: scan)
    storage.load = { _ in throw TestError.failed }
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    await model.enterManually()

    guard case .failed(let failure) = model.phase else {
      Issue.record("Expected failed phase")
      return
    }
    #expect(failure.allowsManualEntry)
  }

  @Test func storedUnreadScanCanBeEnteredManually() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: unavailableClient(), storage: storage)
    let model = ReceiptFlowModel(input: .scan(scan, recognitions: center), recognitions: center)
    await model.performWork()

    await model.enterManually()

    #expect(model.editor != nil)
  }

  @Test func stoppingReadWaitingForConnectionOpensBlankReview() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: offlineClient(), storage: storage, connectivity: .offline)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.stopReadingAndEnterManually()

    #expect(model.editor != nil)
    #expect(center.recognition(for: scan.id) == nil)
  }

  @Test func stoppingRescanWaitingForConnectionKeepsStoredValues() async {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let storage = storage(document: document)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: offlineClient(), storage: storage, connectivity: .offline)
    let model = ReceiptFlowModel(input: .storedReceipt(document.id), recognitions: center)
    await model.performWork()
    model.rescan()
    await model.performWork()

    await model.stopReadingAndEnterManually()

    #expect(model.editor?.draft.merchantName == "Saved")
  }

  @Test func stoppedReadDoesNotShowFailure() async {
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
      Issue.record("Expected the stopped read to leave the phase alone")
      return
    }
  }

  @Test func readReceiptDoesNotStartInEditing() async {
    let model = await reviewingModel(merchantName: "Cafe")

    #expect(!model.startsInEditing)
  }

  @Test func enteringUnreadReceiptManuallyStartsInEditing() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    await model.enterManually()

    #expect(model.startsInEditing)
  }

  @Test func stoppingReadToEnterManuallyStartsInEditing() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: offlineClient(), storage: storage, connectivity: .offline)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.stopReadingAndEnterManually()

    #expect(model.startsInEditing)
  }

  @Test func returningFromFailedRescanDoesNotStartInEditing() async {
    let document = recognizedDocument(pageCount: 2, recognizedCount: 1)
    let storage = storage(document: document)
    let center = ReceiptRecognitionCenter.testing(parsingClient: failingClient(), storage: storage)
    let model = ReceiptFlowModel(input: .storedReceipt(document.id), recognitions: center)
    await model.performWork()
    model.rescan()
    await model.performWork()
    await model.performWork()

    await model.enterManually()

    #expect(!model.startsInEditing)
  }
}
