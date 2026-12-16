import Foundation
import Testing

@testable import open_receipt

@MainActor
struct ReadingAccessTests {
  @Test func admitsReadsUpToFreeLimit() {
    let access = makeAccess()

    for key in usedReads() {
      #expect(access.admit(key))
    }
    #expect(!access.admit("new"))
  }

  @Test func admittingUsesFreeRead() {
    let access = makeAccess()

    _ = access.admit("a")

    #expect(access.freeReadsLeft == ReadingAccess.freeReadLimit - 1)
  }

  @Test func admittingSameKeyAgainUsesNoRead() {
    let access = makeAccess()

    _ = access.admit("a")
    _ = access.admit("a")

    #expect(access.freeReadsLeft == ReadingAccess.freeReadLimit - 1)
  }

  @Test func recordedKeyIsAdmittedAtLimit() {
    let access = makeAccess(store: .memory(usedReads()))

    #expect(access.admit("used-1"))
  }

  @Test func admittedReadIsSaved() {
    let store = FreeReadStore.memory()
    let access = makeAccess(store: store)

    _ = access.admit("a")

    #expect(store.load() == ["a"])
  }

  @Test func releaseReturnsFreeRead() {
    let store = FreeReadStore.memory()
    let access = makeAccess(store: store)
    _ = access.admit("a")

    access.release("a")

    #expect(access.freeReadsLeft == ReadingAccess.freeReadLimit)
    #expect(store.load() == [])
  }

  @Test func readsRecordedElsewhereCountBeforeAdmitting() {
    let store = FreeReadStore.memory()
    let access = makeAccess(store: store)

    store.save(usedReads())

    #expect(!access.admit("new"))
  }

  @Test func unlockedAccessAdmitsWithoutUsingReads() async {
    let access = makeAccess(client: .fixed(isEntitled: true))
    await access.refresh()

    for key in Array(usedReads()) + ["new"] {
      #expect(access.admit(key))
    }
    #expect(access.freeReadsLeft == ReadingAccess.freeReadLimit)
  }

  @Test func admitAfterRefreshingFindsPurchase() async {
    let access = makeAccess(client: .fixed(isEntitled: true), store: .memory(usedReads()))

    let isAdmitted = await access.admitAfterRefreshing("new")

    #expect(isAdmitted)
  }

  @Test func purchaseUnlocks() async throws {
    let access = makeAccess()

    let outcome = try await access.purchase()

    #expect(outcome == .purchased)
    #expect(access.isUnlocked)
  }

  @Test func pendingPurchaseStaysLocked() async throws {
    let access = makeAccess(client: .fixed(isEntitled: false, outcome: .pending))

    let outcome = try await access.purchase()

    #expect(outcome == .pending)
    #expect(!access.isUnlocked)
  }

  @Test func cancelledPurchaseStaysLocked() async throws {
    let access = makeAccess(client: .fixed(isEntitled: false, outcome: .cancelled))

    _ = try await access.purchase()

    #expect(!access.isUnlocked)
  }

  @Test func restoreWithoutPurchaseThrows() async {
    let access = makeAccess()

    do {
      try await access.restore()
      Issue.record("Expected restoring without a purchase to throw")
    } catch {
      #expect(error as? PurchaseError == .nothingToRestore)
    }
  }

  @Test func restoreFindsPurchase() async throws {
    let access = makeAccess(client: .fixed(isEntitled: true))

    try await access.restore()

    #expect(access.isUnlocked)
  }

  @Test func startRestoresClearedStores() async {
    let device = FreeReadStore.memory(["a"])
    let iCloud = FreeReadStore.memory()
    let access = makeAccess(store: .merged([device, iCloud]))

    await access.start()

    #expect(iCloud.load() == ["a"])
  }

  @Test func startFindsTestingChannel() async {
    let access = makeAccess(client: .fixed(isEntitled: false), channel: .testFlight)

    await access.start()

    #expect(access.channel == .testFlight)
    #expect(access.channel.isTesting)
  }

  @Test func settingFreeReadsLeftWhileTesting() async {
    let store = FreeReadStore.memory(usedReads())
    let access = makeAccess(
      client: .fixed(isEntitled: false), channel: .testFlight, store: store)
    await access.start()

    access.setFreeReadsLeftForTesting(2)

    #expect(access.freeReadsLeft == 2)
    #expect(store.load().count == ReadingAccess.freeReadLimit - 2)
  }

  @Test func settingFreeReadsLeftCanUseReads() async {
    let access = makeAccess(client: .fixed(isEntitled: false), channel: .testFlight)
    await access.start()

    access.setFreeReadsLeftForTesting(0)

    #expect(access.freeReadsLeft == 0)
  }

  @Test func settingFreeReadsLeftKeepsRecordedReads() async {
    let access = makeAccess(
      client: .fixed(isEntitled: false), channel: .testFlight, store: .memory(["recorded"]))
    await access.start()

    access.setFreeReadsLeftForTesting(ReadingAccess.freeReadLimit - 2)

    #expect(access.admit("recorded"))
    #expect(access.freeReadsLeft == ReadingAccess.freeReadLimit - 2)
  }

  @Test func settingFreeReadsLeftDoesNothingInAppStore() async {
    let store = FreeReadStore.memory(usedReads())
    let access = makeAccess(client: .fixed(isEntitled: false), channel: .appStore, store: store)
    await access.start()

    access.setFreeReadsLeftForTesting(ReadingAccess.freeReadLimit)

    #expect(access.freeReadsLeft == 0)
    #expect(store.load() == usedReads())
  }

  @Test func removedPurchaseLocksWhileTesting() async {
    let access = makeAccess(client: .fixed(isEntitled: true), channel: .testFlight)
    await access.start()

    await access.removePurchaseForTesting()

    #expect(!access.isUnlocked)
  }

  @Test func removingPurchaseDoesNothingInProduction() async {
    let access = makeAccess(client: .fixed(isEntitled: true), channel: .appStore)
    await access.start()

    await access.removePurchaseForTesting()

    #expect(access.isUnlocked)
  }

  @Test func removedPurchaseCountsInProduction() async {
    let defaults = UserDefaults.isolated()
    let testing = makeAccess(
      client: .fixed(isEntitled: true), channel: .testFlight, defaults: defaults)
    await testing.start()
    await testing.removePurchaseForTesting()
    let production = makeAccess(
      client: .fixed(isEntitled: true), channel: .appStore, defaults: defaults)

    await production.start()

    #expect(production.isUnlocked)
  }

  @Test func buyingAgainReturnsRemovedPurchase() async throws {
    let access = makeAccess(client: .fixed(isEntitled: true), channel: .testFlight)
    await access.start()
    await access.removePurchaseForTesting()

    _ = try await access.purchase()

    #expect(access.isUnlocked)
  }

  @Test func restoringReturnsRemovedPurchase() async throws {
    let access = makeAccess(client: .fixed(isEntitled: true), channel: .testFlight)
    await access.start()
    await access.removePurchaseForTesting()

    try await access.restore()

    #expect(access.isUnlocked)
  }

  @Test func startsLockedBeforeAnyPurchaseIsFound() {
    let access = makeAccess(client: .fixed(isEntitled: true))

    #expect(!access.isUnlocked)
  }

  @Test func startsUnlockedWhenPurchaseWasFoundBefore() async {
    let defaults = UserDefaults.isolated()
    let earlier = makeAccess(client: .fixed(isEntitled: true), defaults: defaults)
    await earlier.start()

    let access = makeAccess(client: .fixed(isEntitled: false), defaults: defaults)

    #expect(access.isUnlocked)
  }

  @Test func unlockedFromBeforeAdmitsWithoutUsingRead() async {
    let defaults = UserDefaults.isolated()
    await makeAccess(client: .fixed(isEntitled: true), defaults: defaults).refresh()
    let access = makeAccess(client: .fixed(isEntitled: true), defaults: defaults)

    #expect(access.admit("new"))
    #expect(access.freeReadsLeft == ReadingAccess.freeReadLimit)
  }

  @Test func startLocksWhenPurchaseIsGone() async {
    let defaults = UserDefaults.isolated()
    await makeAccess(client: .fixed(isEntitled: true), defaults: defaults).start()
    let access = makeAccess(client: .fixed(isEntitled: false), defaults: defaults)

    await access.start()

    #expect(!access.isUnlocked)
  }

  @Test func gonePurchaseIsRemembered() async {
    let defaults = UserDefaults.isolated()
    await makeAccess(client: .fixed(isEntitled: true), defaults: defaults).start()
    await makeAccess(client: .fixed(isEntitled: false), defaults: defaults).start()

    let access = makeAccess(client: .fixed(isEntitled: true), defaults: defaults)

    #expect(!access.isUnlocked)
  }

  @Test func removedPurchaseIsRememberedWhileTesting() async {
    let defaults = UserDefaults.isolated()
    let testing = makeAccess(
      client: .fixed(isEntitled: true), channel: .testFlight, defaults: defaults)
    await testing.start()
    await testing.removePurchaseForTesting()

    let access = makeAccess(client: .fixed(isEntitled: true), defaults: defaults)

    #expect(!access.isUnlocked)
  }

  /// A read key for every free read.
  private func usedReads() -> Set<String> {
    Set((1...ReadingAccess.freeReadLimit).map { "used-\($0)" })
  }

  private func makeAccess(
    client: PurchaseClient = .fixed(isEntitled: false),
    channel: BuildChannel = .appStore,
    store: FreeReadStore = .memory(),
    defaults: UserDefaults? = nil
  ) -> ReadingAccess {
    ReadingAccess(
      client: client,
      store: store,
      defaults: defaults ?? .isolated(),
      resolveChannel: { channel })
  }
}
