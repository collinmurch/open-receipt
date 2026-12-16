import Foundation
import Testing

@testable import open_receipt

@MainActor
struct ReceiptLibraryModelTests {
  @Test func successfulDeleteRemovesReceipt() async {
    let receipt = ReceiptSummary.fixture()
    let model = makeModel(storage: makeStorage(receipts: [receipt]))
    await model.load()

    await model.delete(receipt)

    #expect(model.receipts.isEmpty)
    #expect(model.errorDescription == nil)
  }

  @Test func failedDeleteRestoresReceipt() async {
    let receipt = ReceiptSummary.fixture()
    let model = makeModel(
      storage: makeStorage(receipts: [receipt], deleteError: .deleteFailed))
    await model.load()

    await model.delete(receipt)

    #expect(model.receipts == [receipt])
    #expect(model.errorDescription != nil)
  }

  @Test func deletingUnlistedReceiptDeletesStoredReceipt() async {
    let model = makeModel(storage: makeStorage(receipts: []))
    await model.load()

    await model.delete(ReceiptSummary.fixture())

    #expect(model.receipts.isEmpty)
    #expect(model.errorDescription == nil)
  }

  @Test func failedDeleteOfUnlistedReceiptShowsError() async {
    let model = makeModel(
      storage: makeStorage(receipts: [], deleteError: .deleteFailed))
    await model.load()

    await model.delete(ReceiptSummary.fixture())

    #expect(model.errorDescription != nil)
  }

  @Test func loadGroupsReceiptsIntoSections() async {
    let receipt = ReceiptSummary.fixture()
    let model = makeModel(storage: makeStorage(receipts: [receipt]))

    await model.load()

    #expect(model.sections.map(\.id) == ["2026-08-01"])
    #expect(model.sections.first?.receipts == [receipt])
  }

  @Test func deleteRemovesReceiptFromSections() async {
    let receipt = ReceiptSummary.fixture()
    let model = makeModel(storage: makeStorage(receipts: [receipt]))
    await model.load()

    await model.delete(receipt)

    #expect(model.sections.isEmpty)
  }

  @Test func failedDeleteRestoresReceiptToSections() async {
    let receipt = ReceiptSummary.fixture()
    let model = makeModel(
      storage: makeStorage(receipts: [receipt], deleteError: .deleteFailed))
    await model.load()

    await model.delete(receipt)

    #expect(model.sections.first?.receipts == [receipt])
  }

  @Test func loadIncludesRecentlyDeletedReceipts() async {
    let deletedReceipt = makeDeletedSummary()
    let model = makeModel(
      storage: makeStorage(receipts: [], deletedReceipts: [deletedReceipt]))

    await model.load()

    #expect(model.deletedReceipts == [deletedReceipt])
  }

  @Test func failedRestoreKeepsRecentlyDeletedReceipt() async {
    let deletedReceipt = makeDeletedSummary()
    let model = makeModel(
      storage: makeStorage(
        receipts: [],
        deletedReceipts: [deletedReceipt],
        restoreError: .restoreFailed))
    await model.load()

    await model.restore(deletedReceipt)

    #expect(model.deletedReceipts == [deletedReceipt])
    #expect(model.errorDescription != nil)
  }

  @Test func successfulEmptyTrashClearsRecentlyDeletedReceipts() async {
    let deletedReceipt = makeDeletedSummary()
    let model = makeModel(
      storage: makeStorage(receipts: [], deletedReceipts: [deletedReceipt]))
    await model.load()

    await model.emptyTrash()

    #expect(model.deletedReceipts.isEmpty)
    #expect(model.errorDescription == nil)
  }

  @Test func trashPurgeCheckIsLimitedToOncePerDay() async {
    let counter = CallCounter()
    let start = Date(timeIntervalSince1970: 1_000_000)
    let model = makeModel(
      storage: makeStorage(
        receipts: [],
        purgeExpiredTrash: { _ in counter.increment() }))

    await model.refreshTrashIfNeeded(now: start)
    await model.refreshTrashIfNeeded(now: start.addingTimeInterval(60 * 60))
    await model.refreshTrashIfNeeded(now: start.addingTimeInterval(25 * 60 * 60))

    let purgeCount = counter.value
    #expect(purgeCount == 2)
  }

  @Test func loadChecksForExpiredTrash() async {
    let counter = CallCounter()
    let model = makeModel(
      storage: makeStorage(
        receipts: [],
        purgeExpiredTrash: { _ in counter.increment() }))

    await model.load()

    let purgeCount = counter.value
    #expect(purgeCount == 1)
  }

  @Test func openedReceiptIsRecentlyOpened() async {
    let receipts = makeReceipts(4)
    let model = makeModel(storage: makeStorage(receipts: receipts))
    await model.load()

    model.markOpened(receipts[2].id)

    #expect(model.recentlyOpened == [receipts[2]])
  }

  @Test func recentlyOpenedListsNewestFirst() async {
    let receipts = makeReceipts(4)
    let model = makeModel(storage: makeStorage(receipts: receipts))
    await model.load()

    model.markOpened(receipts[0].id)
    model.markOpened(receipts[1].id)

    #expect(model.recentlyOpened == [receipts[1], receipts[0]])
  }

  @Test func reopeningAReceiptMovesItToTheFront() async {
    let receipts = makeReceipts(4)
    let model = makeModel(storage: makeStorage(receipts: receipts))
    await model.load()

    model.markOpened(receipts[0].id)
    model.markOpened(receipts[1].id)
    model.markOpened(receipts[0].id)

    #expect(model.recentlyOpened == [receipts[0], receipts[1]])
  }

  @Test func recentlyOpenedKeepsThree() async {
    let receipts = makeReceipts(5)
    let model = makeModel(storage: makeStorage(receipts: receipts))
    await model.load()

    for receipt in receipts { model.markOpened(receipt.id) }

    #expect(model.recentlyOpened == [receipts[4], receipts[3], receipts[2]])
  }

  @Test func unsavedReceiptDoesNotPushASavedOneOutOfRecentlyOpened() async {
    let receipts = makeReceipts(5)
    let model = makeModel(storage: makeStorage(receipts: receipts))
    await model.load()

    for receipt in receipts.prefix(3) { model.markOpened(receipt.id) }
    model.markOpened(UUID())

    #expect(model.recentlyOpened == [receipts[2], receipts[1], receipts[0]])
  }

  @Test func receiptOpenedBeforeItIsListedIsRecentlyOpenedOnceListed() async {
    let receipts = makeReceipts(4)
    let listed = Locked(Array(receipts.dropLast()))
    var storage = makeStorage(receipts: [])
    storage.list = { listed.value }
    let model = makeModel(storage: storage)
    await model.load()

    model.markOpened(receipts[3].id)
    listed.value = receipts
    await model.load()

    #expect(model.recentlyOpened == [receipts[3]])
  }

  @Test func recentlyOpenedIsEmptyWhenItWouldBeTheWholeLibrary() async {
    let receipts = makeReceipts(2)
    let model = makeModel(storage: makeStorage(receipts: receipts))
    await model.load()

    for receipt in receipts { model.markOpened(receipt.id) }

    #expect(model.recentlyOpened.isEmpty)
  }

  @Test func recentlyOpenedSkipsUnavailableReceipts() async {
    let receipts = makeReceipts(3) + [ReceiptSummary.fixture(isUnavailable: true)]
    let model = makeModel(storage: makeStorage(receipts: receipts))
    await model.load()

    model.markOpened(receipts[3].id)
    model.markOpened(receipts[0].id)

    #expect(model.recentlyOpened == [receipts[0]])
  }

  @Test func recentlyOpenedIsEmptyWhenItWouldBeEveryAvailableReceipt() async {
    let receipts = makeReceipts(2) + [ReceiptSummary.fixture(isUnavailable: true)]
    let model = makeModel(storage: makeStorage(receipts: receipts))
    await model.load()

    model.markOpened(receipts[0].id)
    model.markOpened(receipts[1].id)

    #expect(model.recentlyOpened.isEmpty)
  }

  @Test func deletedReceiptLeavesRecentlyOpened() async {
    let receipts = makeReceipts(4)
    let recents = RecentReceiptStore.memory()
    let model = makeModel(storage: makeStorage(receipts: receipts), recents: recents)
    await model.load()
    model.markOpened(receipts[0].id)

    await model.delete(receipts[0])

    #expect(model.recentlyOpened.isEmpty)
    #expect(recents.load().isEmpty)
  }

  @Test func failedDeleteKeepsReceiptRecentlyOpened() async {
    let receipts = makeReceipts(4)
    let model = makeModel(
      storage: makeStorage(receipts: receipts, deleteError: .deleteFailed))
    await model.load()
    model.markOpened(receipts[0].id)

    await model.delete(receipts[0])

    #expect(model.recentlyOpened == [receipts[0]])
  }

  @Test func recentlyOpenedIsSavedAndLoaded() async {
    let receipts = makeReceipts(4)
    let recents = RecentReceiptStore.memory()
    makeModel(storage: makeStorage(receipts: receipts), recents: recents)
      .markOpened(receipts[1].id)

    let model = makeModel(storage: makeStorage(receipts: receipts), recents: recents)
    await model.load()

    #expect(model.recentlyOpened == [receipts[1]])
  }

  private func makeModel(
    storage: ReceiptStorageClient,
    recents: RecentReceiptStore = .memory()
  ) -> ReceiptLibraryModel {
    ReceiptLibraryModel(storage: storage, recents: recents)
  }

  private func makeReceipts(_ count: Int) -> [ReceiptSummary] {
    (0..<count).map { _ in ReceiptSummary.fixture() }
  }

  private func makeDeletedSummary() -> DeletedReceiptSummary {
    DeletedReceiptSummary(receipt: ReceiptSummary.fixture(), deletedAt: Date())
  }

  private func makeStorage(
    receipts: [ReceiptSummary],
    deletedReceipts: [DeletedReceiptSummary] = [],
    deleteError: TestError? = nil,
    restoreError: TestError? = nil,
    purgeExpiredTrash: @escaping @Sendable (Date) async throws -> Void = { _ in }
  ) -> ReceiptStorageClient {
    var storage = ReceiptStorageClient.unimplemented
    storage.list = { receipts }
    storage.delete = { _ in
      if let deleteError { throw deleteError }
    }
    storage.listDeleted = { deletedReceipts }
    storage.restore = { _ in
      if let restoreError { throw restoreError }
    }
    storage.purgeExpiredTrash = purgeExpiredTrash
    return storage
  }
}
