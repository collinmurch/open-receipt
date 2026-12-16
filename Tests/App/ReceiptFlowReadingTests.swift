import ReceiptKit
import Testing

@testable import SplitKit
@testable import open_receipt

@MainActor
struct ReceiptFlowReadingTests: ReceiptFlowTesting {
  @Test func recognitionInputStartsRecognizing() {
    let storage = storage(for: ReceiptScan(pages: []))
    let center = ReceiptRecognitionCenter.testing(storage: storage)
    let recognition = center.recognize(ReceiptScan(pages: []))
    let model = ReceiptFlowModel(input: .recognition(recognition), recognitions: center)

    guard case .recognizing(let active) = model.phase else {
      Issue.record("Expected recognizing phase")
      return
    }
    #expect(active === recognition)
  }

  @Test func successfulRecognitionCreatesReviewDraft() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.performWork()

    #expect(model.editor?.draft.merchantName == "Juniper Market")
  }

  @Test func failedRecognitionCanRetry() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let client = ReceiptParsingClient { _ in
      throw TestError.failed
    }
    let center = ReceiptRecognitionCenter.testing(parsingClient: client, storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      Issue.record("Expected failed phase")
      return
    }
    #expect(failure.retry != nil)

    model.retry()

    guard case .recognizing = model.phase else {
      Issue.record("Expected the receipt to be read again")
      return
    }
  }

  @Test func refusedRecognitionCannotRetry() async {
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
    #expect(failure.retry == nil)
  }

  @Test func readWithoutFreeReadsOffersUnlock() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(
      storage: storage, access: .locked(used: ReadingAccess.freeReadLimit))
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.performWork()

    guard case .failed(let failure) = model.phase else {
      Issue.record("Expected failed phase")
      return
    }
    #expect(failure.usesFreeRead)
    #expect(!failure.isError)
    #expect(failure.allowsManualEntry)
  }

  @Test func readWithoutFreeReadsCanRetryAfterUnlocking() async {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let access = ReadingAccess.locked(used: ReadingAccess.freeReadLimit)
    let center = ReceiptRecognitionCenter.testing(storage: storage, access: access)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)
    await model.performWork()

    _ = try? await access.purchase()
    model.retry()
    await performRemainingWork(of: model)

    #expect(model.editor != nil)
  }

  @Test func completedSaveFailureRetriesWithoutParsingAgain() async {
    let scan = ReceiptScan(pages: [])
    let pending = ReceiptDocument.pending(for: scan)
    let parses = CallCounter()
    let saves = FlowFailingSaveSequence(failures: 1)
    var storage = storage(document: pending)
    storage.save = { document in
      if document.recognition.status == .succeeded {
        try await saves.save(document)
      }
    }
    let parsingClient = ReceiptParsingClient { _ in
      parses.increment()
      return ParsedReceipt(merchantName: "Saved")
    }
    let center = ReceiptRecognitionCenter.testing(parsingClient: parsingClient, storage: storage)
    let model = ReceiptFlowModel(input: .recognition(center.recognize(scan)), recognitions: center)

    await model.performWork()
    guard case .failed = model.phase else {
      Issue.record("Expected failed phase")
      return
    }
    model.retry()
    await model.performWork()

    #expect(model.editor != nil)
    let parseCount = parses.value
    #expect(parseCount == 1)
  }

  @Test func newScanStartsRecognizingWhenModelIsAvailable() {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)

    let center = ReceiptRecognitionCenter.testing(storage: storage)
    let model = ReceiptFlowModel(input: .scan(scan, recognitions: center), recognitions: center)

    guard case .recognizing = model.phase else {
      Issue.record("Expected recognizing phase")
      return
    }
  }

  @Test func newScanIsStoredWhenModelIsUnavailable() {
    let scan = ReceiptScan(pages: [])
    let storage = storage(for: scan)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: unavailableClient(), storage: storage)

    let model = ReceiptFlowModel(input: .scan(scan, recognitions: center), recognitions: center)

    guard case .storing = model.phase else {
      Issue.record("Expected storing phase")
      return
    }
    #expect(center.recognition(for: scan.id) == nil)
  }
}

private actor FlowFailingSaveSequence {
  private var failures: Int

  init(failures: Int) {
    self.failures = failures
  }

  func save(_ document: ReceiptDocument) throws {
    if failures > 0 {
      failures -= 1
      throw TestError.failed
    }
  }
}
