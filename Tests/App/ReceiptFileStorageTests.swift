import ReceiptKit
import Testing
import UIKit

@testable import SplitKit
@testable import open_receipt

final class ReceiptFileStorageTests {
  /// A folder only this test uses, removed when it ends.
  private let rootURL = URL.temporaryDirectory.appending(
    path: UUID().uuidString, directoryHint: .isDirectory)
  private let storage: ReceiptFileStorage

  init() {
    storage = ReceiptFileStorage(rootURL: rootURL)
  }

  deinit {
    try? FileManager.default.removeItem(at: rootURL)
  }

  @Test func createStoresPendingDocument() async throws {
    let scan = try makeScan()

    let document = try await storage.create(scan: scan)

    #expect(document.id == scan.id)
    #expect(document.recognition.status == .pending)
    #expect(document.scan.pages.count == 1)
  }

  @Test func createRejectsEmptyScan() async {
    do {
      _ = try await storage.create(scan: ReceiptScan(pages: []))
      Issue.record("Expected an empty scan error")
    } catch let error as ReceiptStorageError {
      guard case .emptyScan = error else {
        Issue.record("Expected an empty scan error")
        return
      }
    } catch {
      Issue.record("Expected a receipt storage error")
    }
  }

  @Test func createBlankStoresEditableDocument() async throws {
    let id = UUID()

    let document = try await storage.createBlank(id: id)

    #expect(document.id == id)
    #expect(document.scan.source == .manual)
    #expect(document.scan.pages.isEmpty)
    #expect(document.recognition.status == .succeeded)
    #expect(document.receipt?.merchant.name == "")
    #expect(document.receipt?.currency == "USD")
    #expect(document.split?.participants.map(\.displayName) == ["Me"])
  }

  @Test func createBlankUsesRequestedCurrency() async throws {
    let document = try await storage.createBlank(id: UUID(), currency: "EUR")

    #expect(document.receipt?.currency == "EUR")
  }

  @Test func createBlankSplitsAdjustmentsProportionallyByDefault() async throws {
    let document = try await storage.createBlank(id: UUID())

    #expect(document.split?.adjustmentMethod == .proportional)
  }

  @Test func createBlankUsesRequestedAdjustmentMethod() async throws {
    let document = try await storage.createBlank(id: UUID(), adjustmentMethod: .even)

    #expect(document.split?.adjustmentMethod == .even)
  }

  @Test func createdBlankCanBeLoaded() async throws {
    let id = UUID()
    _ = try await storage.createBlank(id: id)

    let document = try await storage.load(id: id)

    #expect(document.id == id)
    #expect(document.scan.source == .manual)
  }

  @Test func olderSchemaVersionIsRejected() async throws {
    let created = try await storage.createBlank(id: UUID())
    var legacy = created
    legacy.schemaVersion = ReceiptDocument.currentSchemaVersion - 1
    try writeDirectly(legacy)

    do {
      _ = try await storage.load(id: created.id)
      Issue.record("Expected an unsupported version error")
    } catch let error as ReceiptDocumentError {
      #expect(error == .unsupportedSchemaVersion(ReceiptDocument.currentSchemaVersion - 1))
    }
  }

  @Test func olderSchemaVersionIsListedAsUnavailable() async throws {
    let created = try await storage.createBlank(id: UUID())
    var legacy = created
    legacy.schemaVersion = ReceiptDocument.currentSchemaVersion - 1
    try writeDirectly(legacy)

    let summaries = try await storage.list()

    #expect(summaries.map(\.isUnavailable) == [true])
  }

  @Test func createNamesPageFileByPageIdentifier() async throws {
    let document = try await storage.create(scan: makeScan())

    let page = try #require(document.scan.pages.first)

    #expect(page.file == "pages/\(page.id.uuidString.lowercased()).heic")
  }

  @Test func addPagesAppendsPages() async throws {
    let created = try await storage.create(scan: makeScan())

    let updated = try await storage.addPages(makeScan().pages, to: created.id)

    #expect(updated.scan.pages.count == 2)
    #expect(updated.scan.pages.first == created.scan.pages.first)
  }

  @Test func addedPagesLoadForParsing() async throws {
    let created = try await storage.create(scan: makeScan())
    _ = try await storage.addPages(makeScan().pages, to: created.id)

    let pages = try await storage.loadPages(id: created.id)

    #expect(pages.count == 2)
  }

  @Test func addPagesRejectsEmptyPages() async throws {
    let created = try await storage.create(scan: makeScan())

    do {
      _ = try await storage.addPages([], to: created.id)
      Issue.record("Expected an empty scan error")
    } catch let error as ReceiptStorageError {
      guard case .emptyScan = error else {
        Issue.record("Expected an empty scan error")
        return
      }
    }
  }

  @Test func deletePageRemovesPage() async throws {
    let created = try await storage.create(scan: makeScan())
    let added = try await storage.addPages(makeScan().pages, to: created.id)
    let removedPage = try #require(created.scan.pages.first)

    let updated = try await storage.deletePage(removedPage.id, from: created.id)

    #expect(updated.scan.pages == Array(added.scan.pages.dropFirst()))
  }

  @Test func deletePageRemovesPageFile() async throws {
    let created = try await storage.create(scan: makeScan())
    _ = try await storage.addPages(makeScan().pages, to: created.id)
    let removedPage = try #require(created.scan.pages.first)
    let removedURL =
      rootURL
      .appending(path: created.id.uuidString, directoryHint: .isDirectory)
      .appending(path: removedPage.file)

    _ = try await storage.deletePage(removedPage.id, from: created.id)

    #expect(!FileManager.default.fileExists(atPath: removedURL.path))
  }

  @Test func deleteLastPageIsRejected() async throws {
    let created = try await storage.create(scan: makeScan())
    let page = try #require(created.scan.pages.first)

    do {
      _ = try await storage.deletePage(page.id, from: created.id)
      Issue.record("Expected a last page error")
    } catch let error as ReceiptStorageError {
      guard case .lastPage = error else {
        Issue.record("Expected a last page error")
        return
      }
    }
  }

  @Test func reorderPagesStoresNewOrder() async throws {
    let created = try await storage.create(scan: makeScan())
    let added = try await storage.addPages(makeScan().pages, to: created.id)
    let reversed = Array(added.scan.pages.map(\.id).reversed())

    _ = try await storage.reorderPages(reversed, in: created.id)

    let loaded = try await storage.load(id: created.id)
    #expect(loaded.scan.pages.map(\.id) == reversed)
  }

  @Test func reorderedPagesLoadInNewOrder() async throws {
    let created = try await storage.create(scan: makeScan())
    let added = try await storage.addPages(makeScan().pages, to: created.id)
    let reversed = Array(added.scan.pages.reversed())

    _ = try await storage.reorderPages(reversed.map(\.id), in: created.id)

    let urls = try await storage.pageURLs(id: created.id)
    #expect(
      urls.map(\.lastPathComponent) == reversed.map { URL(filePath: $0.file).lastPathComponent })
  }

  @Test func reorderPagesRejectsMissingPage() async throws {
    let created = try await storage.create(scan: makeScan())
    let added = try await storage.addPages(makeScan().pages, to: created.id)

    do {
      _ = try await storage.reorderPages(
        [try #require(added.scan.pages.first).id], in: created.id)
      Issue.record("Expected a pages changed error")
    } catch let error as ReceiptStorageError {
      guard case .pagesChanged = error else {
        Issue.record("Expected a pages changed error")
        return
      }
    }
  }

  @Test func reorderPagesRejectsDuplicatePage() async throws {
    let created = try await storage.create(scan: makeScan())
    let added = try await storage.addPages(makeScan().pages, to: created.id)
    let first = try #require(added.scan.pages.first).id

    do {
      _ = try await storage.reorderPages([first, first], in: created.id)
      Issue.record("Expected a pages changed error")
    } catch let error as ReceiptStorageError {
      guard case .pagesChanged = error else {
        Issue.record("Expected a pages changed error")
        return
      }
    }
  }

  @Test func saveKeepsStoredPages() async throws {
    let created = try await storage.create(scan: makeScan())
    let added = try await storage.addPages(makeScan().pages, to: created.id)
    var stale = created
    stale.updatedAt = added.updatedAt.addingTimeInterval(1)

    try await storage.save(stale)

    let loaded = try await storage.load(id: created.id)
    #expect(loaded.scan.pages == added.scan.pages)
  }

  @Test func createStoresHEICPage() async throws {
    let scan = try makeScan()
    let document = try await storage.create(scan: scan)

    let urls = try await storage.pageURLs(id: document.id)

    #expect(urls.map(\.pathExtension) == ["heic"])
    #expect(FileManager.default.fileExists(atPath: try #require(urls.first).path))
  }

  @Test func clientFindsWhereEachPageIsStored() async throws {
    let created = try await storage.create(scan: makeScan())
    let pages = try await storage.addPages(makeScan().pages, to: created.id).scan.pages

    let urls = try await ReceiptStorageClient.files(storage).pageURLs(of: pages, in: created.id)

    #expect(pages.count == 2)
    for page in pages {
      #expect(urls[page.id]?.path.hasSuffix(page.file) == true)
    }
  }

  @Test func storedPageLoadsForParsing() async throws {
    let scan = try makeScan()
    let document = try await storage.create(scan: scan)

    let pages = try await storage.loadPages(id: document.id)

    #expect(pages.count == 1)
    #expect(pages[0].orientation == .up)
    #expect(pages[0].image.width == 40)
    #expect(pages[0].image.height == 80)
  }

  @Test func storedPageKeepsItsPixelsAndOrientation() async throws {
    let document = try await storage.create(scan: makeScan(orientation: .right))

    let pages = try await storage.loadPages(id: document.id)

    #expect(pages[0].orientation == .right)
    #expect(pages[0].image.width == 40)
    #expect(pages[0].image.height == 80)
  }

  @Test func storedPageThumbnailIsUpright() async throws {
    let document = try await storage.create(scan: makeScan(orientation: .right))
    let urls = try await storage.pageURLs(id: document.id)
    let url = try #require(urls.first)
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let options =
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
      ] as CFDictionary

    let thumbnail = try #require(CGImageSourceCreateThumbnailAtIndex(source, 0, options))

    #expect(thumbnail.width == 80)
    #expect(thumbnail.height == 40)
  }

  @Test func storedPagePhotoIsUpright() async throws {
    let document = try await storage.create(scan: makeScan(orientation: .right))
    let urls = try await storage.pageURLs(id: document.id)
    let url = try #require(urls.first)

    let photo = try #require(UIImage(contentsOfFile: url.path(percentEncoded: false)))

    #expect(photo.size == CGSize(width: 80, height: 40))
  }

  @Test func listReturnsNewestReceiptFirst() async throws {
    let first = try await storage.create(
      scan: makeScan(capturedAt: Date(timeIntervalSince1970: 1)))
    try await Task.sleep(for: .milliseconds(20))
    let second = try await storage.create(
      scan: makeScan(capturedAt: Date(timeIntervalSince1970: 2)))

    let summaries = try await storage.list()

    #expect(summaries.map(\.id) == [second.id, first.id])
  }

  @Test func deleteMovesReceiptToRecentlyDeleted() async throws {
    let document = try await storage.create(scan: makeScan())

    try await storage.delete(id: document.id)

    let summaries = try await storage.list()
    #expect(summaries.isEmpty)
    let deletedReceipts = try await storage.listDeleted()
    #expect(deletedReceipts.map(\.id) == [document.id])
  }

  @Test func restoreReturnsReceiptToLibrary() async throws {
    let document = try await storage.create(scan: makeScan())
    try await storage.delete(id: document.id)

    try await storage.restore(id: document.id)

    let receipts = try await storage.list()
    let deletedReceipts = try await storage.listDeleted()
    let pages = try await storage.loadPages(id: document.id)
    #expect(receipts.map(\.id) == [document.id])
    #expect(deletedReceipts.isEmpty)
    #expect(pages.count == 1)
  }

  @Test func deletingAgainListsChangesMadeAfterRestoring() async throws {
    var document = try await storage.createBlank(id: UUID())
    try await storage.delete(id: document.id)
    _ = try await storage.listDeleted()
    try await storage.restore(id: document.id)
    document.receipt?.merchant.name = "Juniper Market"
    document.updatedAt = Date()
    try await storage.save(document)

    try await storage.delete(id: document.id)

    let deletedReceipts = try await storage.listDeleted()
    #expect(deletedReceipts.map(\.receipt.merchantName) == ["Juniper Market"])
  }

  @Test func permanentDeleteRemovesDeletedReceipt() async throws {
    let document = try await storage.create(scan: makeScan())
    try await storage.delete(id: document.id)

    try await storage.permanentlyDelete(id: document.id)

    let deletedReceipts = try await storage.listDeleted()
    #expect(deletedReceipts.isEmpty)
  }

  @Test func emptyTrashRemovesAllDeletedReceipts() async throws {
    let first = try await storage.create(scan: makeScan())
    let second = try await storage.create(scan: makeScan())
    try await storage.delete(id: first.id)
    try await storage.delete(id: second.id)

    try await storage.emptyTrash()

    let deletedReceipts = try await storage.listDeleted()
    #expect(deletedReceipts.isEmpty)
  }

  @Test func purgeKeepsReceiptsYoungerThanThirtyDays() async throws {
    let document = try await storage.create(scan: makeScan())
    try await storage.delete(id: document.id)

    try await storage.purgeExpiredTrash(
      now: Date().addingTimeInterval(29 * 24 * 60 * 60))

    let deletedReceipts = try await storage.listDeleted()
    #expect(deletedReceipts.map(\.id) == [document.id])
  }

  @Test func purgeRemovesReceiptsOlderThanThirtyDays() async throws {
    let document = try await storage.create(scan: makeScan())
    try await storage.delete(id: document.id)

    try await storage.purgeExpiredTrash(
      now: Date().addingTimeInterval(31 * 24 * 60 * 60))

    let deletedReceipts = try await storage.listDeleted()
    #expect(deletedReceipts.isEmpty)
  }

  @Test func corruptDocumentRemainsVisibleForDeletion() async throws {
    let document = try await storage.create(scan: makeScan())
    let documentURL =
      rootURL
      .appending(path: document.id.uuidString, directoryHint: .isDirectory)
      .appending(path: "receipt.json")

    try Data("not-json".utf8).write(to: documentURL)

    let summaries = try await storage.list()

    #expect(summaries.count == 1)
    #expect(summaries[0].isUnavailable)
  }

  @Test func unsupportedSchemaVersionIsNotSaved() async throws {
    let created = try await storage.create(scan: makeScan())
    let document = ReceiptDocument(
      schemaVersion: ReceiptDocument.currentSchemaVersion + 1,
      id: created.id,
      createdAt: created.createdAt,
      updatedAt: created.updatedAt,
      presentation: created.presentation,
      scan: created.scan,
      recognition: created.recognition,
      receipt: nil,
      split: nil)

    do {
      try await storage.save(document)
      Issue.record("Expected an unsupported version error")
    } catch let error as ReceiptDocumentError {
      #expect(error == .unsupportedSchemaVersion(ReceiptDocument.currentSchemaVersion + 1))
    }
  }

  @Test func olderSnapshotDoesNotOverwriteNewerSnapshot() async throws {
    let created = try await storage.create(scan: makeScan())
    var newer = created
    newer.updatedAt = created.updatedAt.addingTimeInterval(2)
    newer.recognition.status = .failed
    newer.recognition.failureMessage = "Newer"
    try await storage.save(newer)
    var older = created
    older.updatedAt = created.updatedAt.addingTimeInterval(1)
    older.recognition.status = .failed
    older.recognition.failureMessage = "Older"

    try await storage.save(older)

    let loaded = try await storage.load(id: created.id)
    #expect(loaded.recognition.failureMessage == "Newer")
  }

  @Test func unsafePagePathIsRejected() async throws {
    let created = try await storage.create(scan: makeScan())
    let unsafe = ReceiptDocument(
      schemaVersion: created.schemaVersion,
      id: created.id,
      createdAt: created.createdAt,
      updatedAt: created.updatedAt.addingTimeInterval(1),
      presentation: created.presentation,
      scan: .init(
        capturedAt: created.scan.capturedAt,
        source: created.scan.source,
        pages: [.init(id: UUID(), file: "../outside.heic", mediaType: "image/heic")]),
      recognition: created.recognition,
      receipt: created.receipt,
      split: created.split)
    try writeDirectly(unsafe)

    do {
      _ = try await storage.pageURLs(id: unsafe.id)
      Issue.record("Expected an unsafe path error")
    } catch let error as ReceiptDocumentError {
      #expect(error == .invalidPagePath("../outside.heic"))
    }
  }

  @Test func createUsesRequestedBackgroundStyle() async throws {
    let document = try await storage.create(scan: makeScan(), backgroundStyle: .peach)

    #expect(document.presentation.backgroundStyle == .peach)
  }

  @Test func createBlankUsesRequestedBackgroundStyle() async throws {
    let document = try await storage.createBlank(id: UUID(), backgroundStyle: .mint)

    #expect(document.presentation.backgroundStyle == .mint)
  }

  @Test func listReflectsSavedChanges() async throws {
    let created = try await storage.createBlank(id: UUID())
    _ = try await storage.list()
    var updated = created
    updated.updatedAt = created.updatedAt.addingTimeInterval(1)
    updated.receipt?.merchant.name = "Juniper Market"

    try await storage.save(updated)
    let summaries = try await storage.list()

    #expect(summaries.map(\.merchantName) == ["Juniper Market"])
  }

  @Test func listIncludesDeferredReadDate() async throws {
    let created = try await storage.create(scan: try makeScan())
    let deferredUntil = Date(timeIntervalSince1970: 2_000_000_000)
    var failed = created
    failed.updatedAt = created.updatedAt.addingTimeInterval(1)
    failed.recognition.status = .failed
    failed.recognition.deferredUntil = deferredUntil

    try await storage.save(failed)
    let summaries = try await storage.list()

    #expect(summaries.first?.deferredUntil == deferredUntil)
  }

  @Test func listOmitsDeferredReadDateOnceRead() async throws {
    let created = try await storage.createBlank(id: UUID())
    var succeeded = created
    succeeded.updatedAt = created.updatedAt.addingTimeInterval(1)
    succeeded.recognition.deferredUntil = Date()

    try await storage.save(succeeded)
    let summaries = try await storage.list()

    #expect(summaries.first?.deferredUntil == nil)
  }

  @Test func listReloadsReceiptEditedOutsideStorage() async throws {
    let created = try await storage.createBlank(id: UUID())
    _ = try await storage.list()
    var edited = created
    edited.updatedAt = created.updatedAt.addingTimeInterval(1)
    edited.receipt?.merchant.name = "Edited Elsewhere"

    try writeDirectly(edited)
    let summaries = try await storage.list()

    #expect(summaries.map(\.merchantName) == ["Edited Elsewhere"])
  }

  @Test func loadReturnsReceiptEditedOutsideStorage() async throws {
    let created = try await storage.createBlank(id: UUID())
    _ = try await storage.load(id: created.id)
    var edited = created
    edited.updatedAt = created.updatedAt.addingTimeInterval(1)
    edited.receipt?.merchant.name = "Edited Elsewhere"

    try writeDirectly(edited)
    let loaded = try await storage.load(id: created.id)

    #expect(loaded.receipt?.merchant.name == "Edited Elsewhere")
  }

  @Test func listOmitsDeletedReceiptAfterIndexing() async throws {
    let created = try await storage.createBlank(id: UUID())
    _ = try await storage.list()

    try await storage.delete(id: created.id)
    let summaries = try await storage.list()

    #expect(summaries.isEmpty)
  }

  @Test func indexIsReadByNewStorageInstance() async throws {
    let created = try await storage.createBlank(id: UUID())
    _ = try await storage.list()

    let reopened = ReceiptFileStorage(rootURL: rootURL)
    let summaries = try await reopened.list()

    #expect(summaries.map(\.id) == [created.id])
  }

  @Test func corruptIndexIsRebuilt() async throws {
    let created = try await storage.createBlank(id: UUID())
    try Data("not json".utf8).write(to: rootURL.appending(path: ".index.json"))

    let reopened = ReceiptFileStorage(rootURL: rootURL)
    let summaries = try await reopened.list()

    #expect(summaries.map(\.id) == [created.id])
  }

  @Test func timestampsKeepFractionalSeconds() async throws {
    let created = try await storage.createBlank(id: UUID())
    let json = try String(
      contentsOf:
        rootURL
        .appending(path: created.id.uuidString, directoryHint: .isDirectory)
        .appending(path: "receipt.json"),
      encoding: .utf8)

    #expect(
      json.range(
        of: #"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z"#,
        options: .regularExpression) != nil)
  }

  private func writeDirectly(_ document: ReceiptDocument) throws {
    let documentURL =
      rootURL
      .appending(path: document.id.uuidString, directoryHint: .isDirectory)
      .appending(path: "receipt.json")
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    try encoder.encode(document).write(to: documentURL, options: .atomic)
  }

  /// A scan of one 40 by 80 page, which `orientation` turns upright.
  private func makeScan(
    capturedAt: Date = Date(), orientation: CGImagePropertyOrientation = .up
  ) throws -> ReceiptScan {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(
      size: CGSize(width: 40, height: 80),
      format: format)
    let image = renderer.image { context in
      UIColor.white.setFill()
      context.fill(CGRect(x: 0, y: 0, width: 40, height: 80))
      UIColor.black.setFill()
      context.fill(CGRect(x: 5, y: 5, width: 30, height: 8))
    }
    let cgImage = try #require(image.cgImage)
    let page = ReceiptPage(image: cgImage, orientation: orientation)
    return ReceiptScan(
      pages: [page],
      capturedAt: capturedAt,
      source: .documentCamera)
  }
}
