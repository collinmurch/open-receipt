import SplitKit
import StoreKit
import SwiftUI

/// Whether receipts can be read: unlimited after the one-time purchase, and a few free reads
/// before it. Each free read is recorded under a key when it starts, so a read that is retried,
/// deferred, or resumed later uses one free read in all.
@Observable
final class ReadingAccess {
  static let freeReadLimit = 5

  private(set) var isUnlocked: Bool
  /// The purchase's localized price, once it has loaded.
  private(set) var displayPrice: String?
  private(set) var channel = BuildChannel.current
  private var usedReads: Set<String>

  private let client: PurchaseClient
  private let store: FreeReadStore
  private let defaults: UserDefaults
  private let resolveChannel: @Sendable () async -> BuildChannel

  init(
    client: PurchaseClient,
    store: FreeReadStore,
    isUnlocked: Bool? = nil,
    defaults: UserDefaults = .standard,
    resolveChannel: @escaping @Sendable () async -> BuildChannel = BuildChannel.resolve
  ) {
    self.client = client
    self.store = store
    // Starting from the purchase found last time keeps a buyer from looking locked, and from
    // using a free read, until the App Store answers.
    self.isUnlocked = isUnlocked ?? defaults.bool(forKey: Self.lastKnownUnlockedKey)
    self.defaults = defaults
    self.resolveChannel = resolveChannel
    usedReads = store.load()
  }

  /// Reading without limits or the App Store, for tests and previews.
  static func unlimited() -> ReadingAccess {
    ReadingAccess(
      client: .fixed(isEntitled: true),
      store: .memory(),
      isUnlocked: true,
      defaults: UserDefaults(suiteName: "ReadingAccess.unlimited") ?? .standard,
      resolveChannel: { .appStore })
  }

  var freeReadsLeft: Int {
    max(0, Self.freeReadLimit - usedReads.count)
  }

  /// "1 free read left", "5 free reads left", and so on.
  var freeReadsLeftDescription: String {
    String(inflecting: "^[\(freeReadsLeft) free read](inflect: true) left")
  }

  /// Follows purchases and the free read record for as long as the calling task runs.
  func start() async {
    // The purchase is looked up while the channel resolves, since both can wait on the App Store.
    // The channel decides whether a purchase removed in testing counts, so it's applied first.
    let client = client
    async let isEntitled = client.isEntitled()
    channel = await resolveChannel()
    apply(isEntitled: await isEntitled)
    // Writing the whole record back restores any store that was cleared.
    if !usedReads.isEmpty { store.save(usedReads) }
    let updates = client.updates()
    let changes = store.changes()
    let purchases = Task {
      for await _ in updates { await refresh() }
    }
    let records = Task {
      for await _ in changes { mergeStoredReads() }
    }
    await withTaskCancellationHandler {
      await purchases.value
      await records.value
    } onCancel: {
      purchases.cancel()
      records.cancel()
    }
  }

  func refresh() async {
    apply(isEntitled: await client.isEntitled())
  }

  private func apply(isEntitled: Bool) {
    isUnlocked = isEntitled && !(channel.isTesting && isPurchaseRemovedForTesting)
    defaults.set(isUnlocked, forKey: Self.lastKnownUnlockedKey)
    mergeStoredReads()
  }

  /// Lets a read recorded under `key` start. Without the purchase, a new key uses a free read,
  /// and none is left once they are all used.
  func admit(_ key: String) -> Bool {
    if isUnlocked || usedReads.contains(key) { return true }
    mergeStoredReads()
    guard usedReads.count < Self.freeReadLimit else { return false }
    usedReads.insert(key)
    store.save(usedReads)
    return true
  }

  /// Admits `key` after checking the purchase again, for a read refused before it was known.
  func admitAfterRefreshing(_ key: String) async -> Bool {
    await refresh()
    return admit(key)
  }

  /// Returns the free read recorded under `key`, for a read that ended without using it.
  func release(_ key: String) {
    guard usedReads.remove(key) != nil else { return }
    store.save(usedReads)
  }

  func loadPrice() async throws {
    displayPrice = try await client.displayPrice()
  }

  /// Buys unlimited reading, confirming through `action` when the view offering it passes one.
  func purchase(using action: PurchaseAction? = nil) async throws -> PurchaseOutcome {
    let outcome = try await client.purchase(action)
    if outcome == .purchased {
      isPurchaseRemovedForTesting = false
      await refresh()
    }
    return outcome
  }

  /// Asks the App Store for this account's purchase, and throws when there isn't one.
  func restore() async throws {
    try await client.restore()
    isPurchaseRemovedForTesting = false
    await refresh()
    if !isUnlocked { throw PurchaseError.nothingToRestore }
  }

  /// Sets how many free reads are left, keeping the reads already recorded where it can. Only
  /// builds that test purchases can.
  func setFreeReadsLeftForTesting(_ count: Int) {
    guard channel.isTesting else { return }
    let used = Self.freeReadLimit - min(max(count, 0), Self.freeReadLimit)
    var reads = Set(usedReads.sorted().prefix(used))
    var filler = 0
    while reads.count < used {
      reads.insert("testing-\(filler)")
      filler += 1
    }
    usedReads = reads
    store.save(reads)
  }

  /// Treats this build as if the purchase was never made, until it is bought or restored again.
  /// The App Store keeps the purchase, so only builds that test purchases can.
  func removePurchaseForTesting() async {
    guard channel.isTesting else { return }
    isPurchaseRemovedForTesting = true
    await refresh()
  }

  /// Ignored in the production App Store, so it can only hide a purchase made in testing.
  private var isPurchaseRemovedForTesting: Bool {
    get { defaults.bool(forKey: Self.removedPurchaseKey) }
    set { defaults.set(newValue, forKey: Self.removedPurchaseKey) }
  }

  private static let removedPurchaseKey = "TestingPurchaseRemoved"
  private static let lastKnownUnlockedKey = "LastKnownUnlimitedReading"

  private func mergeStoredReads() {
    let stored = store.load()
    guard !stored.isSubset(of: usedReads) else { return }
    usedReads.formUnion(stored)
    store.save(usedReads)
  }
}
