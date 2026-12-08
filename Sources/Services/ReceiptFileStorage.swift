import Foundation
import ImageIO
import ReceiptKit
import UniformTypeIdentifiers

/// Stores each receipt as a directory of its document and page images. New receipts are built in
/// staging and moved into place whole, and deleted ones wait in a trash directory.
actor ReceiptFileStorage {
  static let live = ReceiptFileStorage()

  private static let documentFileName = "receipt.json"
  private static let deletionRecordFileName = "deletion.json"
  private static let stagingDirectoryName = ".staging"

  private let fileManager = FileManager.default
  private let rootOverride: URL?
  private var cachedRoot: URL?
  private var documentCache: [UUID: CachedDocument] = [:]
  /// Summaries of receipts in Recently Deleted, which don't change while they're there.
  private var deletedSummaries: [UUID: DeletedReceiptSummary] = [:]
  private var index: ReceiptLibraryIndex?
  private var isIndexChanged = false
  private var hasRemovedStagedReceipts = false

  init(rootURL: URL? = nil) {
    rootOverride = rootURL
  }

  func create(
    scan: ReceiptScan,
    backgroundStyle: ReceiptBackgroundStyle = .random()
  ) throws -> ReceiptDocument {
    guard !scan.pages.isEmpty else { throw ReceiptStorageError.emptyScan }
    return try insert(id: scan.id) { directory in
      let now = Date()
      return ReceiptDocument(
        schemaVersion: ReceiptDocument.currentSchemaVersion,
        id: scan.id,
        createdAt: now,
        updatedAt: now,
        presentation: .init(backgroundStyle: backgroundStyle),
        scan: .init(
          capturedAt: scan.capturedAt,
          source: scan.source,
          pages: try writePages(scan.pages, in: directory)),
        recognition: .init(status: .pending, contractVersion: ReceiptModelContract.version),
        receipt: nil,
        split: nil)
    }
  }

  func createBlank(
    id: UUID,
    backgroundStyle: ReceiptBackgroundStyle = .random(),
    currency: String = CurrencySettings.initialDefaultCode,
    adjustmentMethod: ReceiptAdjustmentSplitMethod = AdjustmentSplitSettings.initialDefaultMethod
  ) throws -> ReceiptDocument {
    try insert(id: id) { _ in
      let now = Date()
      return ReceiptDocument(
        schemaVersion: ReceiptDocument.currentSchemaVersion,
        id: id,
        createdAt: now,
        updatedAt: now,
        presentation: .init(backgroundStyle: backgroundStyle),
        scan: .init(capturedAt: now, source: .manual, pages: []),
        recognition: .init(
          status: .succeeded,
          contractVersion: ReceiptModelContract.version,
          completedAt: now),
        receipt: .init(
          merchant: .init(name: ""),
          transaction: .init(localDate: ""),
          currency: currency,
          items: [],
          amounts: .init(subtotal: .init(Money.zero), adjustments: [], total: .init(Money.zero)),
          payment: nil),
        split: .init(
          adjustmentMethod: adjustmentMethod,
          participants: [
            .init(
              id: UUID(),
              displayName: ReceiptParticipant.defaultCurrentUserName,
              source: .init(type: .currentUser, identifier: nil))
          ],
          itemAssignments: []))
    }
  }

  func list() throws -> [ReceiptSummary] {
    if !hasRemovedStagedReceipts {
      try removeStagedReceipts()
      hasRemovedStagedReceipts = true
    }
    return try libraryEntries().map(\.summary)
      .sorted {
        if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
        if $0.capturedAt != $1.capturedAt { return $0.capturedAt > $1.capturedAt }
        return $0.id.uuidString > $1.id.uuidString
      }
  }

  func load(id: UUID) throws -> ReceiptDocument {
    let url = try receiptDirectory(id: id).appending(path: Self.documentFileName)
    let modifiedAt = modificationDate(of: url)
    if let modifiedAt, let cached = documentCache[id], cached.modifiedAt == modifiedAt {
      return cached.document
    }
    let document = try decodeDocument(id: id, at: url)
    if let modifiedAt {
      documentCache[id] = CachedDocument(modifiedAt: modifiedAt, document: document)
    }
    return document
  }

  /// Saves receipt values. Scan pages are owned by `addPages`, `deletePage`, and `reorderPages`,
  /// so a stale snapshot never restores, drops, or reorders pages.
  func save(_ document: ReceiptDocument) throws {
    guard document.schemaVersion == ReceiptDocument.currentSchemaVersion else {
      throw ReceiptDocumentError.unsupportedSchemaVersion(document.schemaVersion)
    }
    let directory = try receiptDirectory(id: document.id)
    var document = document
    if let stored = try? load(id: document.id) {
      guard stored.updatedAt <= document.updatedAt else { return }
      document.scan = stored.scan
    }
    try write(document, in: directory)
  }

  /// Builds a new receipt's directory in staging and then moves it into place, so a receipt is
  /// stored whole or not at all.
  private func insert(
    id: UUID,
    makeDocument: (_ directory: URL) throws -> ReceiptDocument
  ) throws -> ReceiptDocument {
    let stagingURL = try stagingRoot().appending(path: id.uuidString, directoryHint: .isDirectory)
    let receiptURL = try receiptDirectory(id: id)
    guard !fileManager.fileExists(atPath: receiptURL.path) else {
      throw ReceiptStorageError.receiptAlreadyExists(id)
    }

    do {
      try fileManager.createProtectedDirectory(at: stagingURL)
      let document = try makeDocument(stagingURL)
      try write(document, in: stagingURL)
      try fileManager.moveItem(at: stagingURL, to: receiptURL)
      return document
    } catch {
      try? fileManager.removeItem(at: stagingURL)
      throw error
    }
  }

  private func decodeDocument(id: UUID, at url: URL) throws -> ReceiptDocument {
    let data = try Data(contentsOf: url)
    let document = try Self.decoder.decode(ReceiptDocument.self, from: data)
    guard document.schemaVersion == ReceiptDocument.currentSchemaVersion else {
      throw ReceiptDocumentError.unsupportedSchemaVersion(document.schemaVersion)
    }
    guard document.id == id else { throw ReceiptStorageError.identifierMismatch }
    return document
  }

  private func write(_ document: ReceiptDocument, in directory: URL) throws {
    let data = try Self.encoder.encode(document)
    let url = directory.appending(path: Self.documentFileName)
    try data.writeProtected(to: url)
    remember(document, writtenTo: url)
  }

  private static let timestampStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
  private static let wholeSecondTimestampStyle = Date.ISO8601FormatStyle()

  private static let encoder: JSONEncoder = {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .custom { date, encoder in
      var container = encoder.singleValueContainer()
      try container.encode(date.formatted(ReceiptFileStorage.timestampStyle))
    }
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return encoder
  }()

  private static let decoder: JSONDecoder = {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
      let container = try decoder.singleValueContainer()
      let value = try container.decode(String.self)
      if let date = try? ReceiptFileStorage.timestampStyle.parse(value) { return date }
      guard let date = try? ReceiptFileStorage.wholeSecondTimestampStyle.parse(value) else {
        throw DecodingError.dataCorruptedError(
          in: container,
          debugDescription: "Expected an ISO 8601 timestamp.")
      }
      return date
    }
    return decoder
  }()

  private static let indexEncoder = JSONEncoder()
  private static let indexDecoder = JSONDecoder()

  private struct CachedDocument {
    let modifiedAt: Date
    let document: ReceiptDocument
  }

  private struct DeletionRecord: Codable {
    let deletedAt: Date
  }

  /// Summaries of stored receipts, keyed by the modification date of each receipt's file.
  private struct ReceiptLibraryIndex: Codable {
    static let currentVersion = 5

    struct Entry: Codable {
      let modifiedAt: Date
      let summary: ReceiptSummary
    }

    var version = currentVersion
    var entries: [UUID: Entry] = [:]
  }
}

extension ReceiptFileStorage {
  func loadPages(id: UUID) throws -> [ReceiptPage] {
    try pageURLs(document: load(id: id)).map { url in
      guard let page = ReceiptPage(contentsOf: url) else {
        throw ReceiptStorageError.unreadablePage(url.lastPathComponent)
      }
      return page
    }
  }

  func pageURLs(id: UUID) throws -> [URL] {
    try pageURLs(document: load(id: id))
  }

  func addPages(_ pages: [ReceiptPage], to id: UUID) throws -> ReceiptDocument {
    guard !pages.isEmpty else { throw ReceiptStorageError.emptyScan }
    var document = try load(id: id)
    let directory = try receiptDirectory(id: id)
    let added = try writePages(pages, in: directory)
    document.scan.pages += added
    document.updatedAt = max(Date(), document.updatedAt)
    do {
      try write(document, in: directory)
    } catch {
      for page in added {
        try? fileManager.removeItem(at: directory.appending(path: page.file))
      }
      throw error
    }
    return document
  }

  func deletePage(_ pageID: ReceiptDocument.Page.ID, from id: UUID) throws -> ReceiptDocument {
    var document = try load(id: id)
    guard let index = document.scan.pages.firstIndex(where: { $0.id == pageID }) else {
      return document
    }
    guard document.scan.pages.count > 1 else { throw ReceiptStorageError.lastPage }
    let directory = try receiptDirectory(id: id)
    let pageURL = try pageURL(for: document.scan.pages[index], in: directory)
    document.scan.pages.remove(at: index)
    document.updatedAt = max(Date(), document.updatedAt)
    try write(document, in: directory)
    try? fileManager.removeItem(at: pageURL)
    return document
  }

  func reorderPages(_ pageIDs: [ReceiptDocument.Page.ID], in id: UUID) throws
    -> ReceiptDocument
  {
    var document = try load(id: id)
    let pagesByID = Dictionary(uniqueKeysWithValues: document.scan.pages.map { ($0.id, $0) })
    let reordered = pageIDs.compactMap { pagesByID[$0] }
    guard reordered.count == document.scan.pages.count, Set(pageIDs).count == pageIDs.count
    else { throw ReceiptStorageError.pagesChanged }
    guard reordered != document.scan.pages else { return document }
    document.scan.pages = reordered
    document.updatedAt = max(Date(), document.updatedAt)
    try write(document, in: try receiptDirectory(id: id))
    return document
  }

  private func pageURLs(document: ReceiptDocument) throws -> [URL] {
    let directory = try receiptDirectory(id: document.id)
    return try document.scan.pages.map { page in
      let url = try pageURL(for: page, in: directory)
      guard fileManager.fileExists(atPath: url.path) else {
        throw ReceiptStorageError.unreadablePage(url.lastPathComponent)
      }
      return url
    }
  }

  private func pageURL(for page: ReceiptDocument.Page, in directory: URL) throws -> URL {
    guard page.file.hasPrefix("pages/"),
      !page.file.contains(".."),
      page.file.split(separator: "/").count == 2
    else { throw ReceiptDocumentError.invalidPagePath(page.file) }
    let url = directory.appending(path: page.file)
    let standardizedDirectory = directory.standardizedFileURL.path + "/"
    guard url.standardizedFileURL.path.hasPrefix(standardizedDirectory) else {
      throw ReceiptDocumentError.invalidPagePath(page.file)
    }
    return url
  }

  private func writePages(_ pages: [ReceiptPage], in directory: URL) throws
    -> [ReceiptDocument.Page]
  {
    let pagesURL = directory.appending(path: "pages", directoryHint: .isDirectory)
    try fileManager.createProtectedDirectory(at: pagesURL)
    var written: [ReceiptDocument.Page] = []
    do {
      for page in pages {
        let id = UUID()
        let filename = "\(id.uuidString.lowercased()).heic"
        let url = pagesURL.appending(path: filename)
        try Self.heicData(for: page).writeProtected(to: url)
        written.append(
          ReceiptDocument.Page(id: id, file: "pages/\(filename)", mediaType: "image/heic"))
      }
    } catch {
      for page in written {
        try? fileManager.removeItem(at: directory.appending(path: page.file))
      }
      throw error
    }
    return written
  }

  private static func heicData(for page: ReceiptPage) throws -> Data {
    let data = NSMutableData()
    guard let image = ReceiptImageNormalizer.normalized(page.image, orientation: page.orientation),
      let destination = CGImageDestinationCreateWithData(
        data, UTType.heic.identifier as CFString, 1, nil)
    else { throw ReceiptStorageError.cannotEncodePage }
    let properties = [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary
    CGImageDestinationAddImage(destination, image, properties)
    guard CGImageDestinationFinalize(destination) else {
      throw ReceiptStorageError.cannotEncodePage
    }
    return data as Data
  }
}

extension ReceiptFileStorage {
  /// Summaries for every stored receipt. Entries come from the persisted index while a
  /// receipt's file is unchanged, so only new or edited receipts are decoded.
  private func libraryEntries() throws -> [ReceiptLibraryIndex.Entry] {
    let contents = try fileManager.contentsOfDirectory(
      at: try receiptsRoot(),
      includingPropertiesForKeys: nil,
      options: [.skipsHiddenFiles])
    var index = loadIndex()
    var entries: [ReceiptLibraryIndex.Entry] = []
    var storedIDs = Set<UUID>()

    for url in contents {
      guard let id = UUID(uuidString: url.lastPathComponent) else { continue }
      storedIDs.insert(id)
      let modifiedAt = modificationDate(of: url.appending(path: Self.documentFileName))
      if let modifiedAt, let entry = index.entries[id], entry.modifiedAt == modifiedAt {
        entries.append(entry)
        continue
      }
      let entry = libraryEntry(id: id, in: url, modifiedAt: modifiedAt)
      if modifiedAt != nil {
        index.entries[id] = entry
        isIndexChanged = true
      }
      entries.append(entry)
    }

    for id in index.entries.keys where !storedIDs.contains(id) {
      index.entries[id] = nil
      isIndexChanged = true
    }
    self.index = index
    if isIndexChanged {
      try? saveIndex(index)
    }
    return entries
  }

  private func libraryEntry(id: UUID, in directory: URL, modifiedAt: Date?)
    -> ReceiptLibraryIndex.Entry
  {
    let summary: ReceiptSummary
    do {
      summary = try ReceiptSummary(load(id: id))
    } catch {
      summary = .unavailable(
        id: id, date: modificationDate(of: directory) ?? .distantPast, error: error)
    }
    return ReceiptLibraryIndex.Entry(modifiedAt: modifiedAt ?? .distantPast, summary: summary)
  }

  private func removeStagedReceipts() throws {
    let stagingRoot = try stagingURL()
    guard fileManager.fileExists(atPath: stagingRoot.path) else { return }
    let stagedItems = try fileManager.contentsOfDirectory(
      at: stagingRoot,
      includingPropertiesForKeys: nil)
    for item in stagedItems {
      try fileManager.removeItem(at: item)
    }
  }

  private func loadIndex() -> ReceiptLibraryIndex {
    if let index { return index }
    guard let url = try? indexURL(),
      let data = try? Data(contentsOf: url),
      let stored = try? Self.indexDecoder.decode(ReceiptLibraryIndex.self, from: data),
      stored.version == ReceiptLibraryIndex.currentVersion
    else { return ReceiptLibraryIndex() }
    return stored
  }

  private func saveIndex(_ index: ReceiptLibraryIndex) throws {
    let url = try indexURL()
    try Self.indexEncoder.encode(index).writeProtected(to: url)
    isIndexChanged = false
  }

  private func indexURL() throws -> URL {
    try receiptsRoot().appending(path: ".index.json")
  }

  /// Records a document just written to `url`, so later loads and listings skip decoding it.
  private func remember(_ document: ReceiptDocument, writtenTo url: URL) {
    guard let modifiedAt = modificationDate(of: url) else { return }
    documentCache[document.id] = CachedDocument(modifiedAt: modifiedAt, document: document)
    guard let summary = try? ReceiptSummary(document) else { return }
    var index = loadIndex()
    index.entries[document.id] = ReceiptLibraryIndex.Entry(modifiedAt: modifiedAt, summary: summary)
    self.index = index
    isIndexChanged = true
  }

  private func forget(_ id: UUID) {
    documentCache[id] = nil
    var index = loadIndex()
    guard index.entries.removeValue(forKey: id) != nil else { return }
    self.index = index
    isIndexChanged = true
  }
}

extension ReceiptFileStorage {
  func delete(id: UUID) throws {
    let directory = try receiptDirectory(id: id)
    guard fileManager.fileExists(atPath: directory.path) else { return }
    let deletedDirectory = try deletedReceiptDirectory(id: id)
    guard !fileManager.fileExists(atPath: deletedDirectory.path) else {
      throw ReceiptStorageError.receiptAlreadyDeleted(id)
    }

    do {
      try fileManager.moveItem(at: directory, to: deletedDirectory)
      forget(id)
      let deletedAt = Date()
      try fileManager.setAttributes(
        [.modificationDate: deletedAt],
        ofItemAtPath: deletedDirectory.path)
      try writeDeletionRecord(.init(deletedAt: deletedAt), in: deletedDirectory)
    } catch {
      if fileManager.fileExists(atPath: deletedDirectory.path),
        !fileManager.fileExists(atPath: directory.path)
      {
        try? fileManager.moveItem(at: deletedDirectory, to: directory)
      }
      throw error
    }
  }

  /// Summaries of receipts in Recently Deleted. Each is decoded only the first time it's listed.
  func listDeleted() throws -> [DeletedReceiptSummary] {
    let contents = try fileManager.contentsOfDirectory(
      at: try trashRoot(),
      includingPropertiesForKeys: nil,
      options: [.skipsHiddenFiles])
    var summaries: [UUID: DeletedReceiptSummary] = [:]
    for url in contents {
      guard let id = UUID(uuidString: url.lastPathComponent) else { continue }
      summaries[id] = deletedSummaries[id] ?? deletedSummary(id: id, in: url)
    }
    deletedSummaries = summaries
    return summaries.values.sorted {
      if $0.deletedAt != $1.deletedAt { return $0.deletedAt > $1.deletedAt }
      return $0.id.uuidString > $1.id.uuidString
    }
  }

  private func deletedSummary(id: UUID, in directory: URL) -> DeletedReceiptSummary {
    let deletedAt = deletionDate(in: directory)
    let receipt: ReceiptSummary
    do {
      receipt = try ReceiptSummary(
        decodeDocument(id: id, at: directory.appending(path: Self.documentFileName)))
    } catch {
      receipt = .unavailable(
        id: id, date: modificationDate(of: directory) ?? deletedAt, error: error)
    }
    return DeletedReceiptSummary(receipt: receipt, deletedAt: deletedAt)
  }

  func restore(id: UUID) throws {
    let deletedDirectory = try deletedReceiptDirectory(id: id)
    guard fileManager.fileExists(atPath: deletedDirectory.path) else { return }
    let directory = try receiptDirectory(id: id)
    guard !fileManager.fileExists(atPath: directory.path) else {
      throw ReceiptStorageError.receiptAlreadyExists(id)
    }
    try fileManager.moveItem(at: deletedDirectory, to: directory)
    deletedSummaries[id] = nil
    try? fileManager.removeItem(at: directory.appending(path: Self.deletionRecordFileName))
  }

  func permanentlyDelete(id: UUID) throws {
    let directory = try deletedReceiptDirectory(id: id)
    guard fileManager.fileExists(atPath: directory.path) else { return }
    try fileManager.removeItem(at: directory)
  }

  func emptyTrash() throws {
    let contents = try fileManager.contentsOfDirectory(
      at: try trashRoot(),
      includingPropertiesForKeys: nil)
    for url in contents {
      try fileManager.removeItem(at: url)
    }
  }

  /// Deletes receipts deleted more than the retention interval before `now`. Only deletion dates
  /// are read, so expired receipts are never decoded.
  func purgeExpiredTrash(now: Date) throws {
    let expirationDate = now.addingTimeInterval(-DeletedReceiptSummary.retentionInterval)
    let contents = try fileManager.contentsOfDirectory(
      at: try trashRoot(),
      includingPropertiesForKeys: [.contentModificationDateKey],
      options: [.skipsHiddenFiles])
    for url in contents
    where UUID(uuidString: url.lastPathComponent) != nil && deletionDate(in: url) < expirationDate {
      try fileManager.removeItem(at: url)
    }
  }

  private func trashRoot() throws -> URL {
    let trash = try receiptsRoot().appending(path: ".trash", directoryHint: .isDirectory)
    try fileManager.createProtectedDirectory(at: trash)
    return trash
  }

  private func deletedReceiptDirectory(id: UUID) throws -> URL {
    try trashRoot().appending(path: id.uuidString, directoryHint: .isDirectory)
  }

  private func writeDeletionRecord(_ record: DeletionRecord, in directory: URL) throws {
    let url = directory.appending(path: Self.deletionRecordFileName)
    try Self.encoder.encode(record).writeProtected(to: url)
  }

  private func deletionDate(in directory: URL) -> Date {
    let recordURL = directory.appending(path: Self.deletionRecordFileName)
    if let data = try? Data(contentsOf: recordURL),
      let record = try? Self.decoder.decode(DeletionRecord.self, from: data)
    {
      return record.deletedAt
    }
    return modificationDate(of: directory) ?? .distantPast
  }
}

extension ReceiptFileStorage {
  private func receiptsRoot() throws -> URL {
    if let cachedRoot { return cachedRoot }
    let root = try rootOverride ?? fileManager.openReceiptDirectory("Receipts")
    try fileManager.createProtectedDirectory(at: root)
    cachedRoot = root
    return root
  }

  private func receiptDirectory(id: UUID) throws -> URL {
    try receiptsRoot().appending(path: id.uuidString, directoryHint: .isDirectory)
  }

  private func stagingRoot() throws -> URL {
    let staging = try stagingURL()
    try fileManager.createProtectedDirectory(at: staging)
    return staging
  }

  private func stagingURL() throws -> URL {
    try receiptsRoot().appending(path: Self.stagingDirectoryName, directoryHint: .isDirectory)
  }

  private func modificationDate(of url: URL) -> Date? {
    try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
  }
}

nonisolated enum ReceiptStorageError: Error, LocalizedError {
  case emptyScan
  case receiptAlreadyExists(UUID)
  case receiptAlreadyDeleted(UUID)
  case identifierMismatch
  case cannotEncodePage
  case unreadablePage(String)
  case lastPage
  case pagesChanged

  var errorDescription: String? {
    switch self {
    case .emptyScan:
      "The receipt does not contain any photos."
    case .receiptAlreadyExists:
      "A receipt with this identifier already exists."
    case .receiptAlreadyDeleted:
      "This receipt is already in Recently Deleted."
    case .identifierMismatch:
      "The receipt identifier does not match its storage directory."
    case .cannotEncodePage:
      "A receipt photo could not be encoded."
    case .unreadablePage(let name):
      "The receipt photo \(name) could not be opened."
    case .lastPage:
      "A receipt needs at least one photo."
    case .pagesChanged:
      "The receipt photos changed while they were being reordered. Try again."
    }
  }
}
