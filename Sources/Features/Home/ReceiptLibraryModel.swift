import SwiftUI

@Observable
final class ReceiptLibraryModel {
  private(set) var receipts: [ReceiptSummary] = [] {
    didSet { sections = ReceiptLibrarySections.grouped(receipts) }
  }
  /// `receipts` grouped by month, regrouped only when `receipts` changes.
  private(set) var sections: [ReceiptLibrarySection] = []
  private(set) var deletedReceipts: [DeletedReceiptSummary] = []
  private(set) var hasLoaded = false
  var errorDescription: String?

  private let storage: ReceiptStorageClient
  private let recents: RecentReceiptStore
  private var recentIDs: [UUID] {
    didSet { recents.save(recentIDs) }
  }
  private var lastTrashPurgeCheck: Date?

  init(storage: ReceiptStorageClient, recents: RecentReceiptStore) {
    self.storage = storage
    self.recents = recents
    recentIDs = recents.load()
  }

  /// The receipts opened most recently, newest first, or none when they're every receipt that can
  /// be opened, which they would only repeat.
  var recentlyOpened: [ReceiptSummary] {
    let openable = receipts.filter { !$0.isUnavailable }
    let opened = Array(
      recentIDs.lazy.compactMap { id in openable.first { $0.id == id } }.prefix(Self.recentLimit))
    return opened.count < openable.count ? opened : []
  }

  /// Notes that `id` was just opened. A new receipt is noted before it's saved, and may never be,
  /// so more are kept than shown for one left blank not to push a saved one out.
  func markOpened(_ id: ReceiptSummary.ID) {
    recentIDs = Array(([id] + recentIDs.filter { $0 != id }).prefix(Self.storedRecentLimit))
  }

  func load() async {
    var purgeError: any Error?
    do {
      try await purgeExpiredTrashIfNeeded(now: Date())
    } catch {
      purgeError = error
    }
    do {
      async let storedReceipts = storage.list()
      async let storedDeletedReceipts = storage.listDeleted()
      let receipts = try await storedReceipts
      let deletedReceipts = try await storedDeletedReceipts
      if receipts != self.receipts { self.receipts = receipts }
      if deletedReceipts != self.deletedReceipts { self.deletedReceipts = deletedReceipts }
      errorDescription = purgeError?.localizedDescription
    } catch {
      errorDescription = error.localizedDescription
    }
    if !hasLoaded { hasLoaded = true }
  }

  /// Moves `receipt` to Recently Deleted. A receipt deleted while it was first being read may not
  /// be listed yet, so the library reloads once it is gone.
  func delete(_ receipt: ReceiptSummary) async {
    guard let index = receipts.firstIndex(where: { $0.id == receipt.id }) else {
      do {
        try await storage.delete(receipt.id)
      } catch {
        errorDescription = error.localizedDescription
        return
      }
      recentIDs.removeAll { $0 == receipt.id }
      await load()
      return
    }
    guard await remove(at: index, from: \.receipts, while: { try await storage.delete(receipt.id) })
    else { return }
    recentIDs.removeAll { $0 == receipt.id }
    await reloadDeletedReceipts()
  }

  /// Moves `deletedReceipt` back into the library, returning whether it is there.
  @discardableResult
  func restore(_ deletedReceipt: DeletedReceiptSummary) async -> Bool {
    guard let index = deletedReceipts.firstIndex(where: { $0.id == deletedReceipt.id }) else {
      return receipts.contains { $0.id == deletedReceipt.id }
    }
    return await remove(at: index, from: \.deletedReceipts) {
      try await storage.restore(deletedReceipt.id)
      receipts = try await storage.list()
    }
  }

  func permanentlyDelete(_ deletedReceipt: DeletedReceiptSummary) async {
    guard let index = deletedReceipts.firstIndex(where: { $0.id == deletedReceipt.id }) else {
      return
    }
    await remove(at: index, from: \.deletedReceipts) {
      try await storage.permanentlyDelete(deletedReceipt.id)
    }
  }

  func emptyTrash() async {
    let previousReceipts = deletedReceipts
    withAnimation(.smooth(duration: 0.4)) {
      deletedReceipts = []
    }

    do {
      try await storage.emptyTrash()
      errorDescription = nil
    } catch {
      let remainingReceipts = (try? await storage.listDeleted()) ?? previousReceipts
      withAnimation(.smooth(duration: 0.3)) {
        deletedReceipts = remainingReceipts
      }
      errorDescription = error.localizedDescription
    }
  }

  func refreshTrashIfNeeded(now: Date = Date()) async {
    do {
      guard try await purgeExpiredTrashIfNeeded(now: now) else { return }
      deletedReceipts = try await storage.listDeleted()
      errorDescription = nil
    } catch {
      errorDescription = error.localizedDescription
    }
  }

  @discardableResult
  private func purgeExpiredTrashIfNeeded(now: Date) async throws -> Bool {
    if let lastTrashPurgeCheck,
      now.timeIntervalSince(lastTrashPurgeCheck) < Self.trashPurgeCheckInterval
    {
      return false
    }
    lastTrashPurgeCheck = now
    try await storage.purgeExpiredTrash(now)
    return true
  }

  /// Removes the element at `index` right away, then puts it back if `operation` fails.
  @discardableResult
  private func remove<Element>(
    at index: Int,
    from list: ReferenceWritableKeyPath<ReceiptLibraryModel, [Element]>,
    while operation: () async throws -> Void
  ) async -> Bool {
    let element = withAnimation(.smooth(duration: 0.4)) {
      self[keyPath: list].remove(at: index)
    }
    do {
      try await operation()
      errorDescription = nil
      return true
    } catch {
      withAnimation(.smooth(duration: 0.3)) {
        self[keyPath: list].insert(element, at: min(index, self[keyPath: list].endIndex))
      }
      errorDescription = error.localizedDescription
      return false
    }
  }

  private func reloadDeletedReceipts() async {
    do {
      deletedReceipts = try await storage.listDeleted()
      errorDescription = nil
    } catch {
      errorDescription = error.localizedDescription
    }
  }

  private static let recentLimit = 3
  private static let storedRecentLimit = 12
  private static let trashPurgeCheckInterval: TimeInterval = 24 * 60 * 60
}

/// Reloads the receipt library, for screens that change receipts while it is out of view. Equal
/// for the same library, so rebuilding it doesn't redraw the screens that read it.
struct ReceiptLibraryRefreshAction: Equatable, Sendable {
  private let library: ReceiptLibraryModel?

  init(library: ReceiptLibraryModel? = nil) {
    self.library = library
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.library === rhs.library
  }

  func callAsFunction() {
    guard let library else { return }
    Task { await library.load() }
  }
}

extension EnvironmentValues {
  @Entry var receiptLibraryRefresh = ReceiptLibraryRefreshAction()
}
