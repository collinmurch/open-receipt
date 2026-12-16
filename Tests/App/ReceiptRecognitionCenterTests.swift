import CoreGraphics
import Foundation
import ReceiptKit
import Testing

@testable import SplitKit
@testable import open_receipt

@MainActor
struct ReceiptRecognitionCenterTests {
  @Test func recognitionPublishesStreamedPreview() async {
    let preview = ReceiptParsePreview(
      merchantName: "Juniper Market",
      items: [.init(description: "Cold Brew", lineTotal: 6.5)])
    let client = ReceiptParsingClient(
      stream: { _, onPreview in
        await onPreview(preview)
        return ParsedReceipt(merchantName: "Juniper Market")
      })
    let center = ReceiptRecognitionCenter.testing(parsingClient: client)

    let recognition = center.recognize(ReceiptScan(pages: []))
    _ = await recognition.outcome

    #expect(recognition.preview == preview)
  }

  @Test func recognitionSucceedsWithStoredReceipt() async {
    let center = ReceiptRecognitionCenter.testing()
    let scan = ReceiptScan(pages: [])

    let outcome = await center.recognize(scan).outcome

    guard case .recognized(let document) = outcome else {
      Issue.record("Expected a recognized receipt")
      return
    }
    #expect(document.id == scan.id)
    #expect(document.recognition.status == .succeeded)
    #expect(document.receipt?.merchant.name == "Juniper Market")
  }

  @Test func readingStartsBeforeScanIsStored() async {
    let log = Recorder<String>()
    let client = ReceiptParsingClient { _ in
      await log.append("parse")
      return ParsedReceipt(merchantName: "Cafe")
    }
    var storage = ReceiptStorageClient.recognizing()
    storage.create = { scan, style in
      try await Task.sleep(for: .milliseconds(50))
      await log.append("create")
      return ReceiptDocument.pending(id: scan.id, style: style)
    }
    let center = ReceiptRecognitionCenter.testing(parsingClient: client, storage: storage)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    let events = await log.values
    #expect(events == ["parse", "create"])
  }

  @Test func newReceiptUsesRequestedBackgroundStyle() async {
    let center = ReceiptRecognitionCenter.testing()

    let outcome = await center.recognize(ReceiptScan(pages: []), backgroundStyle: .peach).outcome

    guard case .recognized(let document) = outcome else {
      Issue.record("Expected a recognized receipt")
      return
    }
    #expect(document.presentation.backgroundStyle == .peach)
  }

  @Test func newReceiptStartsWithOwner() async throws {
    let center = ReceiptRecognitionCenter.testing(
      people: try await .owned(by: ReceiptOwner(contactIdentifier: "me", displayName: "Alex")))

    let outcome = await center.recognize(ReceiptScan(pages: [])).outcome

    guard case .recognized(let document) = outcome else {
      Issue.record("Expected a recognized receipt")
      return
    }
    let currentUser = document.split?.participants.first { $0.source.type == .currentUser }
    #expect(currentUser?.displayName == "Alex")
    #expect(currentUser?.source.identifier == "me")
  }

  @Test func newReceiptWithoutOwnerUsesDefaultName() async {
    let center = ReceiptRecognitionCenter.testing()

    let outcome = await center.recognize(ReceiptScan(pages: [])).outcome

    guard case .recognized(let document) = outcome else {
      Issue.record("Expected a recognized receipt")
      return
    }
    let currentUser = document.split?.participants.first { $0.source.type == .currentUser }
    #expect(currentUser?.displayName == "Me")
    #expect(currentUser?.source.identifier == nil)
  }

  @Test func rescanKeepsReceiptCurrentUser() async throws {
    let scan = ReceiptScan(pages: [])
    let previous = ReceiptDraft(receipt: ParsedReceipt(merchantName: "Old"), id: scan.id)
    let stored = ReceiptDocument.pending(id: scan.id, style: .mint).updating(from: previous)
    let center = ReceiptRecognitionCenter.testing(
      people: try await .owned(by: ReceiptOwner(contactIdentifier: "me", displayName: "Alex")))

    let outcome = await center.recognize(scan, replacing: stored).outcome

    guard case .recognized(let document) = outcome else {
      Issue.record("Expected a recognized receipt")
      return
    }
    let currentUser = document.split?.participants.first { $0.source.type == .currentUser }
    #expect(currentUser?.displayName == "Me")
  }

  @Test func connectionFailureWaitsForConnectionAndReadsAgain() async {
    let attempts = Recorder<String>()
    let client = ReceiptParsingClient { _ in
      await attempts.append("attempt")
      if await attempts.values.count == 1 { throw ReceiptParserError.connectionUnavailable }
      return ParsedReceipt(merchantName: "Cafe")
    }
    let center = ReceiptRecognitionCenter.testing(parsingClient: client)

    let outcome = await center.recognize(ReceiptScan(pages: [])).outcome

    guard case .recognized = outcome else {
      Issue.record("Expected a recognized receipt")
      return
    }
    let count = await attempts.values.count
    #expect(count == 2)
  }

  @Test func repeatedConnectionFailuresEventuallyFail() async {
    let client = ReceiptParsingClient { _ in
      throw ReceiptParserError.connectionUnavailable
    }
    let center = ReceiptRecognitionCenter.testing(parsingClient: client)

    let outcome = await center.recognize(ReceiptScan(pages: [])).outcome

    guard case .failed(_, let isRetryable) = outcome else {
      Issue.record("Expected a failure")
      return
    }
    #expect(isRetryable)
  }

  @Test func cancellingReadWaitingForConnectionStopsIt() async {
    let client = ReceiptParsingClient { _ in
      throw ReceiptParserError.connectionUnavailable
    }
    let center = ReceiptRecognitionCenter.testing(parsingClient: client, connectivity: .offline)
    let recognition = center.recognize(ReceiptScan(pages: []))

    await center.cancel(recognition)

    guard case .cancelled = await recognition.outcome else {
      Issue.record("Expected a cancelled read")
      return
    }
    #expect(center.recognition(for: recognition.id) == nil)
  }

  @Test func cancelledReadDoesNotRecordFailure() async {
    let recorder = Recorder<ReceiptDocument>()
    let client = ReceiptParsingClient { _ in
      throw ReceiptParserError.connectionUnavailable
    }
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: client,
      storage: .recognizing(recorder: recorder),
      connectivity: .offline)

    await center.cancel(center.recognize(ReceiptScan(pages: [])))

    let saved = await recorder.values
    #expect(saved.isEmpty)
  }

  @Test func failedReadRecordsFailureOnNewReceipt() async {
    let recorder = Recorder<ReceiptDocument>()
    let client = ReceiptParsingClient { _ in
      throw ReceiptParserError.timedOut
    }
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: client,
      storage: .recognizing(recorder: recorder))

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    let saved = await recorder.values
    #expect(saved.last?.recognition.status == .failed)
    #expect(
      saved.last?.recognition.failureMessage == ReceiptParserError.timedOut.localizedDescription)
  }

  @Test func readAtReadingLimitDoesNotCallModel() async {
    let log = Recorder<String>()
    let client = ReceiptParsingClient(
      stream: { _, _ in
        await log.append("parse")
        return ParsedReceipt(merchantName: "Cafe")
      },
      status: { .limitReached(resetDate: nil, canIncreaseLimit: false) })
    let center = ReceiptRecognitionCenter.testing(parsingClient: client)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    let events = await log.values
    #expect(events == [])
  }

  @Test func readAtReadingLimitIsDeferredUntilReset() async {
    let recorder = Recorder<ReceiptDocument>()
    let resetDate = Date().addingTimeInterval(3600)
    let client = ReceiptParsingClient(
      stream: { _, _ in ParsedReceipt(merchantName: "Cafe") },
      status: { .limitReached(resetDate: resetDate, canIncreaseLimit: false) })
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: client,
      storage: .recognizing(recorder: recorder))

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    let saved = await recorder.values
    #expect(saved.last?.recognition.status == .failed)
    #expect(saved.last?.recognition.deferredUntil == resetDate)
  }

  @Test func quotaFailureIsDeferred() async {
    let recorder = Recorder<ReceiptDocument>()
    let resetDate = Date().addingTimeInterval(600)
    let client = ReceiptParsingClient { _ in
      throw ReceiptParserError.quotaLimitReached(resetDate: resetDate)
    }
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: client,
      storage: .recognizing(recorder: recorder))

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    let saved = await recorder.values
    #expect(saved.last?.recognition.deferredUntil == resetDate)
  }

  @Test func otherFailuresAreNotDeferred() async {
    let recorder = Recorder<ReceiptDocument>()
    let client = ReceiptParsingClient { _ in
      throw ReceiptParserError.timedOut
    }
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: client,
      storage: .recognizing(recorder: recorder))

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    let saved = await recorder.values
    #expect(saved.last?.recognition.deferredUntil == nil)
  }

  @Test func resumeReadsDeferredReceiptThatIsDue() async throws {
    let recorder = Recorder<ReceiptDocument>()
    let document = Self.deferredDocument(until: Date().addingTimeInterval(-60))
    let center = try ReceiptRecognitionCenter.testing(
      storage: makeDeferredStorage(document: document, recorder: recorder))

    await center.resumeDeferredReads()

    let saved = await recorder.values
    #expect(saved.last?.id == document.id)
    #expect(saved.last?.recognition.status == .succeeded)
    #expect(saved.last?.recognition.deferredUntil == nil)
  }

  @Test func resumeWaitsForDeferredReceiptThatIsNotDue() async throws {
    let recorder = Recorder<ReceiptDocument>()
    let document = Self.deferredDocument(until: Date().addingTimeInterval(3600))
    let center = try ReceiptRecognitionCenter.testing(
      storage: makeDeferredStorage(document: document, recorder: recorder))

    await center.resumeDeferredReads()

    let saved = await recorder.values
    #expect(saved.isEmpty)
  }

  @Test func resumeWaitsWhileReadingLimitIsReached() async throws {
    let recorder = Recorder<ReceiptDocument>()
    let document = Self.deferredDocument(until: Date().addingTimeInterval(-60))
    let client = ReceiptParsingClient(
      stream: { _, _ in ParsedReceipt(merchantName: "Cafe") },
      status: { .limitReached(resetDate: nil, canIncreaseLimit: false) })
    let center = try ReceiptRecognitionCenter.testing(
      parsingClient: client,
      storage: makeDeferredStorage(document: document, recorder: recorder))

    await center.resumeDeferredReads()

    let saved = await recorder.values
    #expect(saved.isEmpty)
  }

  @Test func deferredReadIsNotUserInitiated() async throws {
    let document = Self.deferredDocument(until: Date().addingTimeInterval(-60))
    let reading = Signal()
    let client = ReceiptParsingClient { _ in
      reading.send()
      try await Task.sleep(for: .seconds(10))
      return ParsedReceipt(merchantName: "Cafe")
    }
    let center = try ReceiptRecognitionCenter.testing(
      parsingClient: client, storage: makeDeferredStorage(document: document))

    let resume = Task { await center.resumeDeferredReads() }
    await reading.wait()

    #expect(center.recognition(for: document.id)?.isUserInitiated == false)
    resume.cancel()
    center.recognition(for: document.id)?.task?.cancel()
  }

  @Test func finishedRecognitionLeavesCenter() async {
    let center = ReceiptRecognitionCenter.testing()
    let recognition = center.recognize(ReceiptScan(pages: []))

    _ = await recognition.outcome

    #expect(center.recognition(for: recognition.id) == nil)
    #expect(center.finishedCount == 1)
    #expect(recognition.status == .finished)
  }

  @Test func recognizingSameScanTwiceReturnsActiveRecognition() {
    let center = ReceiptRecognitionCenter.testing()
    let scan = ReceiptScan(pages: [])

    let first = center.recognize(scan)
    let second = center.recognize(scan)

    #expect(first === second)
  }

  @Test func readUsesFreeRead() async {
    let access = ReadingAccess.locked()
    let center = ReceiptRecognitionCenter.testing(access: access)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    #expect(access.freeReadsLeft == ReadingAccess.freeReadLimit - 1)
  }

  @Test func unlockedReadUsesNoFreeRead() async {
    let access = ReadingAccess(client: .fixed(isEntitled: true), store: .memory(), isUnlocked: true)
    let center = ReceiptRecognitionCenter.testing(access: access)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    #expect(access.freeReadsLeft == ReadingAccess.freeReadLimit)
  }

  @Test func readWithoutFreeReadsNeedsUnlock() async {
    let center = ReceiptRecognitionCenter.testing(
      access: .locked(used: ReadingAccess.freeReadLimit))

    let outcome = await center.recognize(ReceiptScan(pages: [])).outcome

    guard case .needsUnlock = outcome else {
      Issue.record("Expected the read to need unlimited reading")
      return
    }
  }

  @Test func readWithoutFreeReadsDoesNotCallModel() async {
    let log = Recorder<String>()
    let client = ReceiptParsingClient { _ in
      await log.append("parse")
      return ParsedReceipt(merchantName: "Cafe")
    }
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: client, access: .locked(used: ReadingAccess.freeReadLimit))

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    let events = await log.values
    #expect(events == [])
  }

  @Test func readWithoutFreeReadsStoresScan() async {
    let scan = ReceiptScan(pages: [])
    let center = ReceiptRecognitionCenter.testing(
      access: .locked(used: ReadingAccess.freeReadLimit))
    let recognition = center.recognize(scan)

    _ = await recognition.outcome

    #expect(recognition.document?.id == scan.id)
    #expect(recognition.document?.recognition.status == .pending)
  }

  @Test func readsStartedTogetherStopAtFreeLimit() async {
    let client = ReceiptParsingClient { _ in
      try await Task.sleep(for: .milliseconds(20))
      return ParsedReceipt(merchantName: "Cafe")
    }
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: client, access: .locked(used: ReadingAccess.freeReadLimit - 1))

    let first = center.recognize(ReceiptScan(pages: []))
    let second = center.recognize(ReceiptScan(pages: []))

    guard case .recognized = await first.outcome else {
      Issue.record("Expected the first read to finish")
      return
    }
    guard case .needsUnlock = await second.outcome else {
      Issue.record("Expected the second read to need unlimited reading")
      return
    }
  }

  @Test func failedReadReturnsFreeRead() async {
    let access = ReadingAccess.locked()
    let client = ReceiptParsingClient { _ in
      throw ReceiptParserError.timedOut
    }
    let center = ReceiptRecognitionCenter.testing(parsingClient: client, access: access)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    #expect(access.freeReadsLeft == ReadingAccess.freeReadLimit)
  }

  @Test func deferredReadKeepsFreeRead() async {
    let access = ReadingAccess.locked()
    let client = ReceiptParsingClient { _ in
      throw ReceiptParserError.quotaLimitReached(resetDate: Date().addingTimeInterval(600))
    }
    let center = ReceiptRecognitionCenter.testing(parsingClient: client, access: access)

    _ = await center.recognize(ReceiptScan(pages: [])).outcome

    #expect(access.freeReadsLeft == ReadingAccess.freeReadLimit - 1)
  }

  @Test func readCancelledBeforeItemsReturnsFreeRead() async {
    let access = ReadingAccess.locked()
    let client = ReceiptParsingClient { _ in
      throw ReceiptParserError.connectionUnavailable
    }
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: client, access: access, connectivity: .offline)

    await center.cancel(center.recognize(ReceiptScan(pages: [])))

    #expect(access.freeReadsLeft == ReadingAccess.freeReadLimit)
  }

  @Test func readCancelledAfterItemsKeepsFreeRead() async {
    let access = ReadingAccess.locked()
    let shown = Signal()
    let client = ReceiptParsingClient(
      stream: { _, onPreview in
        await onPreview(ReceiptParsePreview(items: [.init(description: "Cold Brew")]))
        shown.send()
        try await Task.sleep(for: .seconds(3600))
        return ParsedReceipt(merchantName: "Cafe")
      })
    let center = ReceiptRecognitionCenter.testing(parsingClient: client, access: access)
    let recognition = center.recognize(ReceiptScan(pages: []))
    await shown.wait()

    await center.cancel(recognition)

    #expect(access.freeReadsLeft == ReadingAccess.freeReadLimit - 1)
  }

  @Test func resumedDeferredReadUsesNoNewFreeRead() async throws {
    let recorder = Recorder<ReceiptDocument>()
    let document = Self.deferredDocument(until: Date().addingTimeInterval(-60))
    let key = ReceiptRecognitionCenter.readKey(
      for: ReceiptRecognition(
        scan: ReceiptScan(id: document.id, pages: []),
        backgroundStyle: .blue,
        document: document))
    let others = (1..<ReadingAccess.freeReadLimit).map { "other-\($0)" }
    let access = ReadingAccess(
      client: .fixed(isEntitled: false), store: .memory(Set([key] + others)), isUnlocked: false)
    let center = try ReceiptRecognitionCenter.testing(
      storage: makeDeferredStorage(document: document, recorder: recorder),
      access: access)

    await center.resumeDeferredReads()

    let saved = await recorder.values
    #expect(saved.last?.recognition.status == .succeeded)
  }

  @Test func deferredReadWithoutFreeReadsStopsWaiting() async throws {
    let recorder = Recorder<ReceiptDocument>()
    let document = Self.deferredDocument(until: Date().addingTimeInterval(-60))
    let center = try ReceiptRecognitionCenter.testing(
      storage: makeDeferredStorage(document: document, recorder: recorder),
      access: .locked(used: ReadingAccess.freeReadLimit))

    await center.resumeDeferredReads()

    let saved = await recorder.values
    #expect(saved.last?.id == document.id)
    #expect(saved.last?.recognition.deferredUntil == nil)
    #expect(saved.last?.recognition.status == .failed)
  }

  @Test func readsOfSameReceiptShareReadKey() {
    let scan = ReceiptScan(pages: [])
    let first = ReceiptRecognition(scan: scan, backgroundStyle: .blue)
    let retry = ReceiptRecognition(
      scan: scan, backgroundStyle: .blue, document: .pending(id: scan.id, style: .blue))

    #expect(
      ReceiptRecognitionCenter.readKey(for: first) == ReceiptRecognitionCenter.readKey(for: retry))
  }

  @Test func rescanHasNewReadKey() {
    let scan = ReceiptScan(pages: [])
    let draft = ReceiptDraft(receipt: ParsedReceipt(merchantName: "Old"), id: scan.id)
    let stored = ReceiptDocument.pending(id: scan.id, style: .mint).updating(from: draft)
    let first = ReceiptRecognition(scan: scan, backgroundStyle: .mint)
    let rescan = ReceiptRecognition(scan: scan, backgroundStyle: .mint, document: stored)

    #expect(
      ReceiptRecognitionCenter.readKey(for: first) != ReceiptRecognitionCenter.readKey(for: rescan))
  }

  private func makeDeferredStorage(
    document: ReceiptDocument,
    recorder: Recorder<ReceiptDocument>? = nil
  ) throws -> ReceiptStorageClient {
    let summary = try ReceiptSummary(document)
    let page = try Self.page()
    var storage = ReceiptStorageClient.recognizing(recorder: recorder)
    storage.list = { [summary] }
    storage.load = { _ in document }
    storage.loadPages = { _ in [page] }
    return storage
  }

  private nonisolated static func deferredDocument(until date: Date) -> ReceiptDocument {
    var document = ReceiptDocument.pending(style: .blue)
    document.scan.pages = [
      ReceiptDocument.Page(id: UUID(), file: "pages/page.heic", mediaType: "image/heic")
    ]
    document.recognition.status = .failed
    document.recognition.deferredUntil = date
    return document
  }

  private nonisolated static func page() throws -> ReceiptPage {
    let context = try #require(
      CGContext(
        data: nil,
        width: 1,
        height: 1,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    return ReceiptPage(image: try #require(context.makeImage()))
  }

  // MARK: Asking about tax and tip

  @Test func recognizedReceiptAsksAboutMissingTaxAndTip() async throws {
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: .reading(.fixture(items: ["Coffee": 4.5])))

    let document = try await recognize(with: center)

    #expect(document.presentation.unconfirmedAdjustments == [.tax, .tip])
  }

  @Test func recognizedReceiptWithTaxAndTipAsksNothing() async throws {
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: .reading(.fixture(items: ["Coffee": 4.5], tax: 0.40, tip: 1)))

    let document = try await recognize(with: center)

    #expect(document.presentation.unconfirmedAdjustments == nil)
  }

  @Test func rescanDoesNotAskAboutEnteredTip() async throws {
    let scan = ReceiptScan(pages: [])
    var previous = ReceiptDraft.fixture(items: ["Coffee": 4.5], id: scan.id)
    previous.tip = 1
    let stored = ReceiptDocument.pending(id: scan.id).updating(from: previous)
    let center = ReceiptRecognitionCenter.testing(
      parsingClient: .reading(.fixture(items: ["Coffee": 4.5])))

    let outcome = await center.recognize(scan, replacing: stored).outcome

    guard case .recognized(let document) = outcome else {
      Issue.record("Expected a recognized receipt")
      return
    }
    #expect(document.presentation.unconfirmedAdjustments == [.tax])
  }

  private func recognize(with center: ReceiptRecognitionCenter) async throws -> ReceiptDocument {
    let outcome = await center.recognize(ReceiptScan(pages: [])).outcome
    guard case .recognized(let document) = outcome else {
      Issue.record("Expected a recognized receipt")
      throw CancellationError()
    }
    return document
  }
}
